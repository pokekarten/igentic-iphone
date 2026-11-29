import Foundation
import XCTest
@testable import iGenticApp

final class LocalWorkspaceAgentTests: XCTestCase {
    private func fixture() throws -> LocalWorkspaceSearch.Report {
        try LocalWorkspaceSearch.report(query: "Termin", list: { ["b", "a"] }, read: {
            $0 == "a" ? "Termin Freitag\n\nTermin Montag" : "Termin Freitag"
        })
    }

    @MainActor
    func testAgentReturnsExactSourceIdentityAndOwnerApprovedPersistence() async throws {
        let source = try fixture()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LocalWorkspaceStore(directory: dir)
        var calls = 0
        let result = await LocalWorkspaceAgent.refine(report: source, focus: "Welcher Termin?", available: { true }, select: { focus, lines in
            calls += 1
            XCTAssertEqual(focus, "Welcher Termin?")
            XCTAssertEqual(lines, ["Termin Freitag", "Termin Montag", "Termin Freitag"])
            return [3, 2]
        }, elapsed: { 0 })
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(result.outcome, .completed)
        let report = try XCTUnwrap(result.report)
        XCTAssertEqual(report.sources, [source.sources[1], source.sources[2]])
        XCTAssertTrue(report.text.hasSuffix("[a:3] Termin Montag\n[b:1] Termin Freitag"))
        XCTAssertFalse(report.text.contains("[a:1]"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
        let draft = try store.preview(name: "auswahl", text: report.text)
        XCTAssertThrowsError(try store.apply(draft, confirmedByOwner: false))
        XCTAssertNil(try store.read(name: "auswahl"))
        try store.apply(draft, confirmedByOwner: true)
        XCTAssertEqual(try LocalWorkspaceStore(directory: dir).read(name: "auswahl"), report.text)
    }

    @MainActor
    func testAgentRejectsInvalidIndicesAndAbstentionWithoutFallback() async throws {
        let source = try fixture()
        for ids in [[], [0], [4], [1, 1], [1, 2, 3, 4]] {
            var calls = 0
            let result = await LocalWorkspaceAgent.refine(report: source, focus: "Termin?", available: { true }, select: { _, _ in
                calls += 1; return ids
            }, elapsed: { 0 })
            XCTAssertEqual(result.outcome, .selectionRejected)
            XCTAssertNil(result.report)
            XCTAssertEqual(calls, 1)
        }
    }

    @MainActor
    func testAgentStopsBeforeProviderForUnavailableInvalidOrExpiredInput() async throws {
        let source = try fixture()
        let unavailable = await LocalWorkspaceAgent.refine(report: source, focus: "Termin?", available: { false }, select: { _, _ in
            XCTFail("unavailable provider"); return [1]
        }, elapsed: { 0 })
        XCTAssertEqual(unavailable.outcome, .modelUnavailable)
        let invalid = await LocalWorkspaceAgent.refine(report: source, focus: "", available: { XCTFail("invalid focus"); return true }, select: { _, _ in
            XCTFail("invalid focus"); return [1]
        }, elapsed: { 0 })
        XCTAssertEqual(invalid.outcome, .inputRejected)
        let expired = await LocalWorkspaceAgent.refine(report: source, focus: "Termin?", available: { true }, select: { _, _ in
            XCTFail("expired task"); return [1]
        }, elapsed: { 60 })
        XCTAssertEqual(expired.outcome, .expired)
        let sensitive = try LocalWorkspaceSearch.report(query: "Kontakt", list: { ["a"] }, read: { _ in "Kontakt: " + ["demo", "@", "example", ".", "com"].joined() })
        let rejected = await LocalWorkspaceAgent.refine(report: sensitive, focus: "Kontakt?", available: { true }, select: { _, _ in
            XCTFail("sensitive data must not reach provider"); return [1]
        }, elapsed: { 0 })
        XCTAssertEqual(rejected.outcome, .inputRejected)
    }

    @MainActor
    func testAgentSuppressesCancelledAndLateResults() async throws {
        let source = try fixture()
        let cancelled = await Task { @MainActor in
            await LocalWorkspaceAgent.refine(report: source, focus: "Termin?", available: { true }, select: { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }; return [1]
            }, elapsed: { 0 })
        }.value
        XCTAssertEqual(cancelled.outcome, .cancelled)
        XCTAssertNil(cancelled.report)
        var time: TimeInterval = 0
        let late = await LocalWorkspaceAgent.refine(report: source, focus: "Termin?", available: { true }, select: { _, _ in
            time = 60; return [1]
        }, elapsed: { time })
        XCTAssertEqual(late.outcome, .expired)
        XCTAssertNil(late.report)
    }
}
