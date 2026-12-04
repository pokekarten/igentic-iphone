import Foundation
import XCTest
@testable import iGenticApp

final class LocalEvidenceQueueTests: XCTestCase {
    private func fixture(_ body: (URL, URL, LocalEvidenceQueue) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("state"), workspace = root.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let store = LocalWorkspaceStore(directory: workspace)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        try body(state, workspace, .init(directory: state))
    }

    func testFIFOAcrossReopenAndFailedTaskDoesNotBlockNext() throws {
        try fixture { state, workspace, queue in
            let a = try queue.enqueue(), b = try queue.enqueue(), c = try queue.enqueue()
            let reopened = LocalEvidenceQueue(directory: state)
            XCTAssertEqual(try reopened.snapshot(), [a, b, c])
            XCTAssertThrowsError(try reopened.runNext(id: b.id, query: "Budget", mode: .literal, workspace: workspace)) {
                XCTAssertEqual($0 as? LocalEvidenceQueue.Failure, .notNext)
            }
            XCTAssertEqual(try reopened.snapshot(), [a, b, c])
            XCTAssertThrowsError(try reopened.runNext(id: a.id, query: "Absent", mode: .literal, workspace: workspace))
            let result = try reopened.runNext(id: b.id, query: "Budget", mode: .literal, workspace: workspace)
            XCTAssertTrue(result.report.hasSuffix("[a:1] Budget 42"))
            let jobs = try queue.snapshot()
            XCTAssertEqual(jobs.map(\.status), [.stopped, .completed, .pending])
            XCTAssertEqual(jobs[1].stages, LocalEvidenceTask.plan)
            XCTAssertThrowsError(try queue.runNext(id: b.id, query: "Budget", mode: .literal, workspace: workspace))
            XCTAssertEqual(try queue.pruneFinished(), 2)
            XCTAssertEqual(try queue.snapshot(), [c])
            let raw = try String(contentsOf: state.appendingPathComponent("evidence-queue.json"), encoding: .utf8)
            XCTAssertFalse(raw.contains("Budget")); XCTAssertFalse(raw.contains(workspace.path))
            XCTAssertEqual(try LocalWorkspaceStore(directory: workspace).read(name: "a"), "Budget 42")
        }
    }

    func testInterruptedHeadRequiresMatchingAttemptAndFreshExecution() throws {
        try fixture { state, workspace, queue in
            var a = try queue.enqueue(); let b = try queue.enqueue()
            let old = UUID(); a.attempt = old; a.status = .running; a.stages = [.authorize]
            let storage = LocalEvidenceStateFile<LocalEvidenceQueue.Record>(directory: state, filename: "evidence-queue.json", maxBytes: 16384)
            try storage.save(.init(schema: 1, jobs: [a, b]))
            XCTAssertThrowsError(try queue.runNext(id: a.id, query: "Budget", mode: .literal, workspace: workspace)) {
                XCTAssertEqual($0 as? LocalEvidenceQueue.Failure, .recoveryRequired)
            }
            XCTAssertThrowsError(try queue.runNext(id: b.id, query: "Budget", mode: .literal, workspace: workspace))
            XCTAssertThrowsError(try queue.runNext(id: a.id, query: "Budget", mode: .literal, workspace: workspace, restartAttempt: UUID())) {
                XCTAssertEqual($0 as? LocalEvidenceQueue.Failure, .staleRecovery)
            }
            XCTAssertEqual(try queue.snapshot(), [a, b])
            XCTAssertEqual(try queue.pruneFinished(), 0)
            _ = try queue.runNext(id: a.id, query: "Budget", mode: .literal, workspace: workspace, restartAttempt: old)
            let current = try queue.snapshot()
            XCTAssertNotEqual(current[0].attempt, old); XCTAssertEqual(current[0].status, .completed)
            XCTAssertEqual(current[1], b)
            XCTAssertThrowsError(try queue.runNext(id: a.id, query: "Budget", mode: .literal, workspace: workspace, restartAttempt: old))
        }
    }

    func testCapacityAndNonterminalPrune() throws {
        try fixture { _, _, queue in
            for _ in 0..<LocalEvidenceQueue.capacity { _ = try queue.enqueue() }
            let before = try queue.snapshot()
            XCTAssertThrowsError(try queue.enqueue()) { XCTAssertEqual($0 as? LocalEvidenceQueue.Failure, .full) }
            XCTAssertEqual(try queue.pruneFinished(), 0)
            XCTAssertEqual(try queue.snapshot(), before)
        }
    }

    func testMalformedQueueRejectedWithoutReplacingIt() throws {
        try fixture { state, workspace, queue in
            let a = try queue.enqueue()
            var b = try queue.enqueue(); b.status = .running; b.attempt = UUID()
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let bytes = try encoder.encode(LocalEvidenceQueue.Record(schema: 1, jobs: [a, b]))
            let file = state.appendingPathComponent("evidence-queue.json")
            try bytes.write(to: file)
            XCTAssertThrowsError(try queue.snapshot())
            XCTAssertThrowsError(try queue.enqueue())
            XCTAssertThrowsError(try queue.runNext(id: a.id, query: "Budget", mode: .literal, workspace: workspace))
            XCTAssertEqual(try Data(contentsOf: file), bytes)
        }
    }
}
