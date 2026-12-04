import Foundation
import XCTest
@testable import iGenticApp

final class LocalMixedReadPlanTests: XCTestCase {
    typealias Planner = LocalMixedReadPlan
    @MainActor
    func testBothRealToolsRunInProposedOrderOnlyAfterReview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = try await Planner.prepare(goal: "Termin", query: "Budget Zeder", note: "a", available: { true }, propose: { goal, query, note in
            XCTAssertEqual([goal, query, note], ["Termin", "Budget Zeder", "a"])
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
            return [.note, .search]
        }, elapsed: { 0 })
        XCTAssertThrowsError(try Planner.execute(plan, workspace: root, confirmedByOwner: false, elapsed: { XCTFail("unconfirmed"); return 0 }))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        let store = LocalWorkspaceStore(directory: root)
        let source = "Budget 42\n\nRaum Zeder"
        try store.apply(store.preview(name: "a", text: source), confirmedByOwner: true)
        let reports = try Planner.execute(plan, workspace: root, confirmedByOwner: true, elapsed: { 0 })
        XCTAssertEqual(reports.count, 2)
        XCTAssertTrue(reports[0].hasPrefix("Lokale Notizübersicht"))
        XCTAssertTrue(reports[1].hasPrefix("Lokaler Belegauszug"))
        XCTAssertTrue(reports[1].hasSuffix("[a:1] Budget 42\n[a:3] Raum Zeder"))
        XCTAssertEqual(try store.read(name: "a"), source)
    }

    @MainActor
    func testInvalidProposalsAndScopeNeverExecute() async throws {
        for operations: [Planner.Operation] in [[], [.note, .note], [.search, .note, .search]] {
            do {
                _ = try await Planner.prepare(goal: "Termin", query: "Budget", note: "a", available: { true }, propose: { _, _, _ in operations }, elapsed: { 0 })
                XCTFail("invalid plan accepted")
            } catch { XCTAssertEqual(error as? Planner.Failure, .invalidProposal) }
        }
        do {
            _ = try await Planner.prepare(goal: "Termin", query: "Budget", note: "../a", available: { XCTFail("invalid scope"); return true }, propose: { _, _, _ in XCTFail("invalid scope"); return [.note] }, elapsed: { 0 })
            XCTFail("invalid note accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .invalidInput) }
    }

    @MainActor
    func testSelectedSingleToolAndFailureOrExpiry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let single = try await Planner.prepare(goal: "Budget", query: "Budget", note: "absent", available: { true }, propose: { _, _, _ in [.search] }, elapsed: { 0 })
        XCTAssertEqual(try Planner.execute(single, workspace: root, confirmedByOwner: true, elapsed: { 0 }).count, 1)
        let both = try await Planner.prepare(goal: "Budget", query: "Budget", note: "absent", available: { true }, propose: { _, _, _ in [.search, .note] }, elapsed: { 0 })
        XCTAssertThrowsError(try Planner.execute(both, workspace: root, confirmedByOwner: true, elapsed: { 0 }))
        var calls = 0
        XCTAssertThrowsError(try Planner.execute(both, workspace: root, confirmedByOwner: true, elapsed: { calls += 1; return calls == 1 ? 0 : 60 })) {
            XCTAssertEqual($0 as? Planner.Failure, .expired)
        }
        XCTAssertEqual(try store.read(name: "a"), "Budget 42")
    }
    @MainActor
    func testSingleCandidateNeedsNoUnusedInput() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let search = try await Planner.prepare(goal: "Budget", query: "Budget", note: "", available: { true }, propose: { _, _, _ in [.search] }, elapsed: { 0 })
        XCTAssertEqual(try Planner.execute(search, workspace: root, confirmedByOwner: true, elapsed: { 0 }).count, 1)
        let note = try await Planner.prepare(goal: "Notiz lesen", query: "", note: "a", available: { true }, propose: { _, _, _ in [.note] }, elapsed: { 0 })
        XCTAssertEqual(try Planner.execute(note, workspace: root, confirmedByOwner: true, elapsed: { 0 }).count, 1)
    }

    @MainActor
    func testAbsentCandidatesNeverBecomeModelAuthority() async throws {
        let cases: [(String, String, [Planner.Operation])] = [("Budget", "", [.note]), ("", "a", [.search]), ("Budget", "", [.search, .note])]
        for (query, note, ops) in cases {
            do {
                _ = try await Planner.prepare(goal: "Budget", query: query, note: note, available: { true }, propose: { _, _, _ in ops }, elapsed: { 0 })
                XCTFail("absent candidate accepted")
            } catch { XCTAssertEqual(error as? Planner.Failure, .invalidProposal) }
        }
        do {
            _ = try await Planner.prepare(goal: "Budget", query: "", note: "", available: { XCTFail("no candidates"); return true }, propose: { _, _, _ in XCTFail("no candidates"); return [.search] }, elapsed: { 0 })
            XCTFail("empty plan accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .invalidInput) }
    }
    @MainActor
    func testSingleOwnerChoiceWorksWithoutModelAndStillNeedsReview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        for (query, note, operation) in [("Budget", "", Planner.Operation.search), ("", "a", .note)] {
            let plan = try await Planner.prepareWithLocalChoice(goal: "Budget", query: query, note: note,
                available: { XCTFail("model availability not needed"); return false },
                propose: { _, _, _ in XCTFail("model must not run"); return [] }, elapsed: { 0 })
            XCTAssertEqual(plan.operations, [operation])
            XCTAssertThrowsError(try Planner.execute(plan, workspace: root, confirmedByOwner: false, elapsed: { 0 }))
            XCTAssertEqual(try Planner.execute(plan, workspace: root, confirmedByOwner: true, elapsed: { 0 }).count, 1)
        }
        XCTAssertEqual(try store.read(name: "a"), "Budget 42")
    }

    @MainActor
    func testMultipleCandidatesStillRequireModelAndSingleInputsStillValidated() async throws {
        do {
            _ = try await Planner.prepareWithLocalChoice(goal: "Budget", query: "Budget", note: "a",
                available: { false }, propose: { _, _, _ in XCTFail("unavailable model"); return [.search] }, elapsed: { 0 })
            XCTFail("model availability bypassed")
        } catch { XCTAssertEqual(error as? Planner.Failure, .unavailable) }
        let plan = try await Planner.prepareWithLocalChoice(goal: "Budget", query: "Budget", note: "a",
            available: { true }, propose: { _, _, _ in [.note, .search] }, elapsed: { 0 })
        XCTAssertEqual(plan.operations, [.note, .search])
        for (query, note) in [("", "../a"), ("", "")] {
            do {
                _ = try await Planner.prepareWithLocalChoice(goal: "Budget", query: query, note: note,
                    available: { XCTFail("invalid scope"); return true },
                    propose: { _, _, _ in XCTFail("invalid scope"); return [.note] }, elapsed: { 0 })
                XCTFail("invalid plan accepted")
            } catch { XCTAssertEqual(error as? Planner.Failure, .invalidInput) }
        }
    }
}
