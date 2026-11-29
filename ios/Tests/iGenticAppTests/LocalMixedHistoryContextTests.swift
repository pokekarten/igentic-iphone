import Foundation
import XCTest
@testable import iGenticApp

final class LocalMixedHistoryContextTests: XCTestCase {
    typealias Planner = LocalMixedReadPlan
    typealias History = LocalMixedTaskHistory

    @MainActor
    func testReopenedHistorySuppliesOnlyAggregateCountsToReviewedPlan() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = root.appendingPathComponent("notes")
        let store = LocalWorkspaceStore(directory: notes)
        try store.apply(store.preview(name: "privatname", text: "Sonderthema 42"), confirmedByOwner: true)
        let directory = root.appendingPathComponent("history")
        let history = History(directory: directory)
        let previous = try await Planner.prepare(goal: "Privater Auftrag", query: "Sonderthema", note: "privatname", available: { true }, propose: { _, _, _ in [.search, .note] }, elapsed: { 0 })
        let full = try Planner.executeRecorded(previous, workspace: notes, confirmedByOwner: true, elapsed: { 0 })
        try history.append(full.receipt, confirmedByOwner: true)
        let early = try await Planner.executeAdaptive(previous, workspace: notes, confirmedByOwner: true, available: { true }, decide: { _, _, _ in .finish }, elapsed: { 0 })
        try history.append(early.receipt, confirmedByOwner: true)
        let reopened = History(directory: directory)
        let plan = try await Planner.prepareWithHistory(goal: "Neuer Auftrag", query: "Sonderthema", note: "privatname", useHistory: true, history: reopened, available: { true }, propose: { _, _, _, summary in
            let counts = try XCTUnwrap(summary)
            XCTAssertEqual(counts, .init(retained: 2, searchOnly: 1, noteOnly: 0, searchThenNote: 1, noteThenSearch: 0, skippedSearch: 0, skippedNote: 1))
            for privateValue in ["Privater Auftrag", "privatname", "Sonderthema", full.receipt.id.uuidString, notes.path] {
                XCTAssertFalse(counts.promptContext.contains(privateValue))
            }
            return [.note, .search]
        }, elapsed: { 0 })
        XCTAssertEqual(plan.operations, [.note, .search])
        XCTAssertThrowsError(try Planner.execute(plan, workspace: notes, confirmedByOwner: false, elapsed: { 0 }))
        XCTAssertEqual(try Planner.execute(plan, workspace: notes, confirmedByOwner: true, elapsed: { 0 }).count, 2)
        XCTAssertEqual(try reopened.snapshot(), [full.receipt, early.receipt])
        XCTAssertThrowsError(try reopened.remove(id: early.receipt.id, confirmedByOwner: false))
        XCTAssertEqual(try reopened.snapshot(), [full.receipt, early.receipt])
        try reopened.remove(id: early.receipt.id, confirmedByOwner: true)
        XCTAssertEqual(try History(directory: directory).snapshot(), [full.receipt])
        XCTAssertEqual(try reopened.planningSummary(), .init(retained: 1, searchOnly: 0, noteOnly: 0, searchThenNote: 1, noteThenSearch: 0, skippedSearch: 0, skippedNote: 0))
        XCTAssertThrowsError(try reopened.remove(id: early.receipt.id, confirmedByOwner: true)) {
            XCTAssertEqual($0 as? History.Failure, .missing)
        }
        XCTAssertEqual(try reopened.snapshot(), [full.receipt])
    }

    @MainActor
    func testOptOutAndSingleToolDoNotReadCorruptHistory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let file = root.appendingPathComponent("mixed-task-history.json")
        let corrupt = Data("{}".utf8)
        try corrupt.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        let history = History(directory: root)
        let plan = try await Planner.prepareWithHistory(goal: "Budget", query: "Budget", note: "a", useHistory: false, history: history, available: { true }, propose: { _, _, _, summary in
            XCTAssertNil(summary); return [.search]
        }, elapsed: { 0 })
        XCTAssertEqual(plan.operations, [.search])
        let direct = try await Planner.prepareWithHistory(goal: "Budget", query: "Budget", note: "", useHistory: true, history: history, available: { XCTFail("no model needed"); return false }, propose: { _, _, _, _ in XCTFail("no history or model needed"); return [] }, elapsed: { 0 })
        XCTAssertEqual(direct.operations, [.search])
        do {
            _ = try await Planner.prepareWithHistory(goal: "Budget", query: "Budget", note: "a", useHistory: true, history: history, available: { true }, propose: { _, _, _, _ in XCTFail("corrupt history released"); return [.search] }, elapsed: { 0 })
            XCTFail("corrupt history accepted")
        } catch { }
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
    }

    @MainActor
    func testHistoryCannotBypassValidationOrCreateStorage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let history = History(directory: root)
        do {
            _ = try await Planner.prepareWithHistory(goal: "Budget", query: "Budget", note: "../a", useHistory: true, history: history, available: { XCTFail("invalid request"); return true }, propose: { _, _, _, _ in XCTFail("invalid request"); return [.search] }, elapsed: { 0 })
            XCTFail("invalid scope accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .invalidInput) }
        do {
            _ = try await Planner.prepareWithHistory(goal: "Budget", query: "Budget", note: "a", useHistory: true, history: history, available: { true }, propose: { _, _, _, summary in
                XCTAssertEqual(summary?.retained, 0); return [.note, .note]
            }, elapsed: { 0 })
            XCTFail("duplicate proposal accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .invalidProposal) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
}
