import Foundation
import XCTest
@testable import iGenticApp

final class LocalMixedTaskHistoryTests: XCTestCase {
    typealias Planner = LocalMixedReadPlan
    typealias History = LocalMixedTaskHistory

    @MainActor
    func testExplicitRetentionReopenAndClearWithoutPrivateContent() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = root.appendingPathComponent("notes")
        let directory = root.appendingPathComponent("history")
        let store = LocalWorkspaceStore(directory: notes)
        try store.apply(store.preview(name: "privatname", text: "Sonderthema 42"), confirmedByOwner: true)
        let plan = try await Planner.prepareWithLocalChoice(goal: "Geheimer Arbeitsauftrag", query: "Sonderthema", note: "", available: { false }, propose: { _, _, _ in XCTFail("unexpected model"); return [] }, elapsed: { 0 })
        let outcome = try Planner.executeRecorded(plan, workspace: notes, confirmedByOwner: true, elapsed: { 0 })
        let history = History(directory: directory)
        XCTAssertTrue(try history.snapshot().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertThrowsError(try history.append(outcome.receipt, confirmedByOwner: false))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        try history.append(outcome.receipt, confirmedByOwner: true)
        XCTAssertEqual(try History(directory: directory).snapshot(), [outcome.receipt])
        let raw = try String(contentsOf: directory.appendingPathComponent("mixed-task-history.json"), encoding: .utf8)
        for forbidden in ["Geheimer", "Sonderthema", "privatname", notes.path] {
            XCTAssertFalse(raw.contains(forbidden))
        }
        XCTAssertEqual(outcome.receipt.completed, [.search])
        XCTAssertNil(outcome.receipt.skipped)
        XCTAssertThrowsError(try history.append(outcome.receipt, confirmedByOwner: true)) {
            XCTAssertEqual($0 as? History.Failure, .duplicate)
        }
        XCTAssertThrowsError(try history.clear(confirmedByOwner: false))
        XCTAssertEqual(try history.snapshot(), [outcome.receipt])
        try history.clear(confirmedByOwner: true)
        XCTAssertTrue(try History(directory: directory).snapshot().isEmpty)
        XCTAssertEqual(try store.read(name: "privatname"), "Sonderthema 42")
    }

    @MainActor
    func testAdaptiveReceiptDoesNotClaimSkippedOperationRan() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = root.appendingPathComponent("notes")
        let store = LocalWorkspaceStore(directory: notes)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let plan = try await Planner.prepare(goal: "Budget", query: "Budget", note: "missing", available: { true }, propose: { _, _, _ in [.search, .note] }, elapsed: { 0 })
        let outcome = try await Planner.executeAdaptive(plan, workspace: notes, confirmedByOwner: true, available: { true }, decide: { _, _, _ in .finish }, elapsed: { 0 })
        XCTAssertEqual(outcome.receipt.completed, [.search]); XCTAssertEqual(outcome.receipt.skipped, .note)
        let history = History(directory: root.appendingPathComponent("history"))
        try history.append(outcome.receipt, confirmedByOwner: true)
        XCTAssertEqual(try history.snapshot(), [outcome.receipt])
        XCTAssertThrowsError(try Planner.executeRecorded(plan, workspace: notes, confirmedByOwner: true, elapsed: { 0 }))
        XCTAssertEqual(try history.snapshot(), [outcome.receipt])
    }

    @MainActor
    func testCapacityNoEvictionAndCorruptRecordFailsClosed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = root.appendingPathComponent("notes")
        let store = LocalWorkspaceStore(directory: notes)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let plan = try await Planner.prepareWithLocalChoice(goal: "Budget", query: "Budget", note: "", available: { false }, propose: { _, _, _ in XCTFail("unexpected model"); return [] }, elapsed: { 0 })
        let directory = root.appendingPathComponent("history")
        let history = History(directory: directory)
        for _ in 0..<History.capacity {
            let result = try Planner.executeRecorded(plan, workspace: notes, confirmedByOwner: true, elapsed: { 0 })
            try history.append(result.receipt, confirmedByOwner: true)
        }
        let before = try history.snapshot()
        let extra = try Planner.executeRecorded(plan, workspace: notes, confirmedByOwner: true, elapsed: { 0 })
        XCTAssertThrowsError(try history.append(extra.receipt, confirmedByOwner: true)) {
            XCTAssertEqual($0 as? History.Failure, .full)
        }
        XCTAssertEqual(try history.snapshot(), before)
        let removed = before[History.capacity / 2]
        try history.remove(id: removed.id, confirmedByOwner: true)
        let remaining = before.filter { $0.id != removed.id }
        XCTAssertEqual(try History(directory: directory).snapshot(), remaining)
        try history.append(extra.receipt, confirmedByOwner: true)
        XCTAssertEqual(try history.snapshot(), remaining + [extra.receipt])
        let file = directory.appendingPathComponent("mixed-task-history.json")
        let bad = Data("{}".utf8)
        try bad.write(to: file)
        XCTAssertThrowsError(try history.snapshot())
        XCTAssertThrowsError(try history.append(extra.receipt, confirmedByOwner: true))
        XCTAssertThrowsError(try history.clear(confirmedByOwner: true))
        XCTAssertThrowsError(try history.remove(id: extra.receipt.id, confirmedByOwner: true))
        XCTAssertEqual(try Data(contentsOf: file), bad)
    }
}
