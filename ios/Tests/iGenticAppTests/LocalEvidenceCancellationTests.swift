import Foundation
import XCTest
@testable import iGenticApp
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

final class LocalEvidenceCancellationTests: XCTestCase {
    private func fixture(_ body: (URL, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("state"), workspace = root.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let store = LocalWorkspaceStore(directory: workspace)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        try body(state, workspace)
    }

    func testPendingCancellationReleasesNextSlot() throws {
        try fixture { state, workspace in
            let queue = LocalEvidenceQueue(directory: state)
            let a = try queue.enqueue(), b = try queue.enqueue()
            XCTAssertThrowsError(try queue.cancelNext(id: b.id))
            XCTAssertThrowsError(try queue.cancelNext(id: a.id, attempt: UUID()))
            let cancelled = try queue.cancelNext(id: a.id)
            XCTAssertEqual(cancelled.status, .cancelled)
            XCTAssertNil(cancelled.attempt)
            XCTAssertTrue(cancelled.stages.isEmpty)
            let reopened = LocalEvidenceQueue(directory: state)
            XCTAssertEqual(try reopened.snapshot(), [cancelled, b])
            XCTAssertThrowsError(try reopened.cancelNext(id: a.id))
            XCTAssertThrowsError(try reopened.runNext(id: a.id, query: "Budget", mode: .literal, workspace: workspace))
            _ = try reopened.runNext(id: b.id, query: "Budget", mode: .literal, workspace: workspace)
            XCTAssertEqual(try reopened.snapshot().map(\.status), [.cancelled, .completed])
            XCTAssertEqual(try reopened.pruneFinished(), 2)
        }
    }

    func testAbandonedHeadRequiresAttemptAndCannotCancelHeldLock() throws {
        try fixture { state, workspace in
            let queue = LocalEvidenceQueue(directory: state)
            var a = try queue.enqueue(); let b = try queue.enqueue()
            let attempt = UUID()
            a.attempt = attempt; a.status = .running; a.stages = [.authorize]
            let storage = LocalEvidenceStateFile<LocalEvidenceQueue.Record>(directory: state, filename: "evidence-queue.json", maxBytes: 16384)
            try storage.save(.init(schema: 1, jobs: [a, b]))
            XCTAssertThrowsError(try queue.cancelNext(id: a.id))
            XCTAssertThrowsError(try queue.cancelNext(id: a.id, attempt: UUID()))
            let fd = try storage.lock()
            XCTAssertThrowsError(try queue.cancelNext(id: a.id, attempt: attempt)) {
                XCTAssertEqual($0 as? LocalEvidenceCheckpoint.Failure, .busy)
            }
            _ = close(fd)
            XCTAssertEqual(try queue.snapshot(), [a, b])
            let cancelled = try queue.cancelNext(id: a.id, attempt: attempt)
            XCTAssertEqual(cancelled.status, .cancelled)
            XCTAssertEqual(cancelled.attempt, attempt)
            XCTAssertEqual(cancelled.stages, [.authorize])
            XCTAssertThrowsError(try queue.runNext(id: a.id, query: "Budget", mode: .literal, workspace: workspace, restartAttempt: attempt))
            _ = try queue.runNext(id: b.id, query: "Budget", mode: .literal, workspace: workspace)
            XCTAssertEqual(try LocalWorkspaceStore(directory: workspace).read(name: "a"), "Budget 42")
        }
    }

    func testSingleCheckpointCancellationIsCorrelatedAndTerminal() throws {
        try fixture { state, workspace in
            let checkpoint = LocalEvidenceCheckpoint(directory: state)
            let storage = LocalEvidenceStateFile<LocalEvidenceCheckpoint.Record>(directory: state, filename: "evidence-task.json", maxBytes: 2048)
            XCTAssertThrowsError(try checkpoint.cancel(id: UUID()))
            let record = LocalEvidenceCheckpoint.Record(schema: 1, id: UUID(), status: .running, stages: [.authorize])
            try storage.save(record)
            XCTAssertThrowsError(try checkpoint.cancel(id: UUID()))
            let fd = try storage.lock()
            XCTAssertThrowsError(try checkpoint.cancel(id: record.id))
            _ = close(fd)
            XCTAssertEqual(try checkpoint.snapshot(), record)
            let cancelled = try checkpoint.cancel(id: record.id)
            XCTAssertEqual(cancelled.status, .cancelled)
            XCTAssertEqual(cancelled.stages, record.stages)
            XCTAssertEqual(try LocalEvidenceCheckpoint(directory: state).snapshot(), cancelled)
            XCTAssertThrowsError(try checkpoint.cancel(id: record.id))
            XCTAssertThrowsError(try checkpoint.run(query: "Budget", mode: .literal, workspace: workspace, restartID: record.id))
            _ = try checkpoint.run(query: "Budget", mode: .literal, workspace: workspace)
            XCTAssertEqual(try checkpoint.snapshot()?.status, .completed)
            XCTAssertNotEqual(try checkpoint.snapshot()?.id, record.id)
        }
    }
}
