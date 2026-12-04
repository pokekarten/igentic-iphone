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
    @MainActor
    func testCombinedAgentUsesActualAdaptiveRetrievalAndVerifiedSelection() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\n\nRaum Zeder"), confirmedByOwner: true)
        try store.apply(store.preview(name: "b", text: "Budget 17"), confirmedByOwner: true)
        var calls = 0
        let result = await LocalWorkspaceAgent.runTask(query: "budget zeder", focus: "Welcher Raum?", workspace: root,
            available: { true }, select: { focus, lines in
                calls += 1
                XCTAssertEqual(focus, "Welcher Raum?")
                XCTAssertEqual(lines, ["Budget 42", "Raum Zeder"])
                return [2]
            }, elapsed: { 0 })
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(result.outcome, .completed)
        let report = try XCTUnwrap(result.report)
        XCTAssertTrue(report.text.hasSuffix("[a:3] Raum Zeder"))
        XCTAssertEqual(try store.listNames(), ["a", "b"])
        XCTAssertEqual(try store.read(name: "a"), "Budget 42\n\nRaum Zeder")
        let draft = try store.preview(name: "auswahl", text: report.text)
        XCTAssertThrowsError(try store.apply(draft, confirmedByOwner: false))
        try store.apply(draft, confirmedByOwner: true)
        XCTAssertEqual(try LocalWorkspaceStore(directory: root).read(name: "auswahl"), report.text)
    }

    @MainActor
    func testCombinedAgentStopsBeforeInferenceOnNoEvidencePolicyOrDeadline() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        try store.apply(store.preview(name: "b", text: "Konto " + restricted), confirmedByOwner: true)
        for (query, expected) in [("Absent", AgentLoopDocumentResult.Outcome.selectionRejected), ("Konto", .inputRejected)] {
            let result = await LocalWorkspaceAgent.runTask(query: query, focus: "Welche Angabe?", workspace: root,
                available: { true }, select: { _, _ in XCTFail("unexpected inference"); return [1] }, elapsed: { 0 })
            XCTAssertEqual(result.outcome, expected)
            XCTAssertNil(result.report)
        }
        var calls = 0
        let expired = await LocalWorkspaceAgent.runTask(query: "Budget", focus: "Welche Angabe?", workspace: root,
            available: { true }, select: { _, _ in XCTFail("expired task"); return [1] }, elapsed: { calls += 1; return calls == 1 ? 0 : 60 })
        XCTAssertEqual(expired.outcome, .expired)
        XCTAssertNil(expired.report)
    }
}
