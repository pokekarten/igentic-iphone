import Foundation
import XCTest
@testable import iGenticApp

final class LocalEvidenceCheckpointTests: XCTestCase {
    private func fixture(_ body: (URL, URL, LocalEvidenceCheckpoint) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("state")
        let workspace = root.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let store = LocalWorkspaceStore(directory: workspace)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        try body(state, workspace, .init(directory: state))
    }

    private func seed(_ state: URL, _ record: LocalEvidenceCheckpoint.Record) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let url = state.appendingPathComponent("evidence-task.json")
        try encoder.encode(record).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func testCompletionAndFailurePersistWithoutInputOrEvidence() throws {
        try fixture { state, workspace, checkpoint in
            XCTAssertNil(try checkpoint.snapshot())
            let result = try checkpoint.run(query: "Budget", mode: .literal, workspace: workspace)
            XCTAssertEqual(result.completed, LocalEvidenceTask.plan)
            let reopened = LocalEvidenceCheckpoint(directory: state)
            let first = try XCTUnwrap(reopened.snapshot())
            XCTAssertEqual(first.status, .completed)
            XCTAssertEqual(first.stages, LocalEvidenceTask.plan)
            let bytes = try String(contentsOf: state.appendingPathComponent("evidence-task.json"), encoding: .utf8)
            XCTAssertFalse(bytes.contains("Budget"))
            XCTAssertFalse(bytes.contains(workspace.path))
            XCTAssertThrowsError(try reopened.run(query: "Absent", mode: .literal, workspace: workspace))
            let second = try XCTUnwrap(reopened.snapshot())
            XCTAssertNotEqual(first.id, second.id)
            XCTAssertEqual(second.status, .stopped)
            XCTAssertEqual(second.stages, [.authorize, .retrieve])
        }
    }

    func testInterruptedAttemptRequiresExplicitFreshRestart() throws {
        try fixture { state, workspace, checkpoint in
            let record = LocalEvidenceCheckpoint.Record(schema: 1, id: UUID(), status: .running, stages: [.authorize])
            try seed(state, record)
            XCTAssertThrowsError(try checkpoint.run(query: "Budget", mode: .literal, workspace: workspace)) {
                XCTAssertEqual($0 as? LocalEvidenceCheckpoint.Failure, .recoveryRequired)
            }
            XCTAssertThrowsError(try checkpoint.run(query: "Budget", mode: .literal, workspace: workspace, restartID: UUID())) {
                XCTAssertEqual($0 as? LocalEvidenceCheckpoint.Failure, .staleRecovery)
            }
            XCTAssertEqual(try checkpoint.snapshot(), record)
            _ = try checkpoint.run(query: "Budget", mode: .literal, workspace: workspace, restartID: record.id)
            let fresh = try XCTUnwrap(checkpoint.snapshot())
            XCTAssertNotEqual(fresh.id, record.id); XCTAssertEqual(fresh.status, .completed)
            XCTAssertThrowsError(try checkpoint.run(query: "Budget", mode: .literal, workspace: workspace, restartID: record.id))
            XCTAssertEqual(try checkpoint.snapshot(), fresh)
        }
    }

    func testInvalidJournalFailsClosedAndMissingDirectoryNotCreated() throws {
        try fixture { state, workspace, checkpoint in
            let invalid = LocalEvidenceCheckpoint.Record(schema: 1, id: UUID(), status: .completed, stages: [.retrieve])
            try seed(state, invalid)
            XCTAssertThrowsError(try checkpoint.run(query: "Budget", mode: .literal, workspace: workspace)) {
                XCTAssertEqual($0 as? LocalEvidenceCheckpoint.Failure, .invalid)
            }
            let missing = state.appendingPathComponent("missing")
            XCTAssertThrowsError(try LocalEvidenceCheckpoint(directory: missing).snapshot())
            XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
        }
    }
}
