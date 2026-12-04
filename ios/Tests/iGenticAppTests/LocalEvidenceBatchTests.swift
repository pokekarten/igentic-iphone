import Foundation
import XCTest
@testable import iGenticApp

final class LocalEvidenceBatchTests: XCTestCase {
    private func fixture(_ body: (URL, URL, LocalEvidenceQueue) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("state"), workspace = root.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let store = LocalWorkspaceStore(directory: workspace)
        try store.apply(store.preview(name: "a", text: "Budget 42\nRaum Zeder"), confirmedByOwner: true)
        try body(state, workspace, .init(directory: state))
    }
    private func requests(_ pairs: [(UUID, String)]) throws -> [LocalEvidenceBatch.Request] {
        try LocalEvidenceBatch.decode(JSONSerialization.data(withJSONObject: pairs.map {
            ["id": $0.0.uuidString, "mode": "adaptive", "query": $0.1]
        }))
    }

    func testBatchExecutesTwoRealJobsInOrderWithoutPersistingInput() throws {
        try fixture { state, workspace, queue in
            let a = try queue.enqueue(), b = try queue.enqueue(), c = try queue.enqueue()
            var ids: [UUID] = [], reports: [String] = []
            try LocalEvidenceBatch.run(requests([(a.id, "Budget Zeder"), (b.id, "Raum")]), queue: queue, workspace: workspace) { id, result in
                ids.append(id); reports.append(result.report)
            }
            XCTAssertEqual(ids, [a.id, b.id]); XCTAssertTrue(reports[0].contains("[a:1] Budget 42"))
            XCTAssertTrue(reports[1].contains("[a:2] Raum Zeder"))
            let jobs = try LocalEvidenceQueue(directory: state).snapshot()
            XCTAssertEqual(jobs.map(\.status), [.completed, .completed, .pending]); XCTAssertEqual(jobs[2], c)
            let raw = try String(contentsOf: state.appendingPathComponent("evidence-queue.json"), encoding: .utf8)
            XCTAssertFalse(raw.contains("Budget")); XCTAssertFalse(raw.contains(workspace.path))
            XCTAssertEqual(try LocalWorkspaceStore(directory: workspace).read(name: "a"), "Budget 42\nRaum Zeder")
        }
    }

    func testBatchRejectsWrongPrefixBeforeWorkAndStopsOnFailure() throws {
        try fixture { _, workspace, queue in
            let a = try queue.enqueue(), b = try queue.enqueue(), c = try queue.enqueue()
            var delivered: [UUID] = []
            XCTAssertThrowsError(try LocalEvidenceBatch.run(requests([(a.id, "Budget"), (c.id, "Raum")]), queue: queue, workspace: workspace) { id, _ in delivered.append(id) })
            XCTAssertEqual(try queue.snapshot(), [a, b, c]); XCTAssertTrue(delivered.isEmpty)
            XCTAssertThrowsError(try LocalEvidenceBatch.run(requests([(a.id, "Budget"), (b.id, "Absent"), (c.id, "Raum")]), queue: queue, workspace: workspace) { id, _ in delivered.append(id) })
            XCTAssertEqual(delivered, [a.id])
            XCTAssertEqual(try queue.snapshot().map(\.status), [.completed, .stopped, .pending])
        }
    }

    func testRejectsMalformedManifestAndDuplicateIDs() throws {
        let id = UUID().uuidString
        for raw in ["[]", "{}", "not json", String(repeating: "x", count: 8193),
                    "[{\"id\":\"\(id)\",\"mode\":\"adaptive\",\"query\":\"ok\",\"path\":\"extra\"}]",
                    "[{\"id\":\"\(id)\",\"mode\":\"bad\",\"query\":\"ok\"}]",
                    "[{\"id\":\"\(id)\",\"mode\":\"adaptive\",\"query\":\" \"}]",
                    "[{\"id\":\"\(id)\",\"mode\":\"allTerms\",\"query\":\"a b c d e f g h i\"}]"] {
            XCTAssertThrowsError(try LocalEvidenceBatch.decode(Data(raw.utf8)))
        }
        let duplicate = UUID()
        XCTAssertThrowsError(try requests([(duplicate, "Budget"), (duplicate, "Raum")]))
    }

    func testDeliveryFailureDoesNotReplayOrRunNext() throws {
        try fixture { _, workspace, queue in
            let a = try queue.enqueue(), b = try queue.enqueue()
            XCTAssertThrowsError(try LocalEvidenceBatch.run(requests([(a.id, "Budget"), (b.id, "Raum")]), queue: queue, workspace: workspace) { _, _ in
                throw CocoaError(.fileWriteUnknown)
            })
            XCTAssertEqual(try queue.snapshot().map(\.status), [.completed, .pending])
        }
    }
    func testSubmitAllocatesAndExecutesInOrder() throws {
        try fixture { _, workspace, queue in
            let data = Data(#"[{"mode":"adaptive","query":"Budget Zeder"},{"mode":"literal","query":"Raum"}]"#.utf8)
            var ids: [UUID] = [], delivered: [UUID] = []
            try LocalEvidenceBatch.submit(data, queue: queue, workspace: workspace, reserved: { ids = $0 }, deliver: { id, result in
                delivered.append(id)
                XCTAssertTrue(result.report.contains("[a:"))
            })
            XCTAssertEqual(ids.count, 2)
            XCTAssertEqual(delivered, ids)
            XCTAssertEqual(try queue.snapshot().map(\.id), ids)
            XCTAssertEqual(try queue.snapshot().map(\.status), [.completed, .completed])
        }
    }

    func testSubmitRejectsInvalidOrOverCapacityBeforeReservation() throws {
        try fixture { _, workspace, queue in
            let invalid = Data(#"[{"mode":"literal","query":"Budget"},{"mode":"adaptive","query":" "}]"#.utf8)
            let valid = Data(#"[{"mode":"literal","query":"Budget"}]"#.utf8)
            let data = Data(("[" + Array(repeating: #"{"mode":"literal","query":"Budget"}"#, count: 16).joined(separator: ",") + "]").utf8)
            func submit(_ manifest: Data) throws {
                try LocalEvidenceBatch.submit(manifest, queue: queue, workspace: workspace, reserved: { _ in XCTFail("unexpected reservation") }, deliver: { _, _ in XCTFail("unexpected execution") })
            }
            XCTAssertThrowsError(try submit(invalid))
            XCTAssertTrue(try queue.snapshot().isEmpty)
            let existing = try queue.enqueue()
            XCTAssertThrowsError(try submit(valid)) { XCTAssertEqual($0 as? LocalEvidenceQueue.Failure, .unfinishedJobs) }
            XCTAssertEqual(try queue.snapshot(), [existing])
            _ = try queue.cancelNext(id: existing.id)
            let before = try queue.snapshot()
            XCTAssertThrowsError(try submit(data)) { XCTAssertEqual($0 as? LocalEvidenceQueue.Failure, .full) }
            XCTAssertEqual(try queue.snapshot(), before)
        }
    }

    func testSubmitFailurePreservesReservedRemainingSlots() throws {
        try fixture { _, workspace, queue in
            let data = Data(#"[{"mode":"literal","query":"Absent"},{"mode":"literal","query":"Budget"}]"#.utf8)
            var ids: [UUID] = []
            XCTAssertThrowsError(try LocalEvidenceBatch.submit(data, queue: queue, workspace: workspace, reserved: { ids = $0 }, deliver: { _, _ in XCTFail("unexpected delivery") }))
            XCTAssertEqual(ids.count, 2)
            XCTAssertEqual(try queue.snapshot().map(\.id), ids)
            XCTAssertEqual(try queue.snapshot().map(\.status), [.stopped, .pending])
            _ = try queue.runNext(id: ids[1], query: "Budget", mode: .literal, workspace: workspace)
            XCTAssertEqual(try queue.snapshot().map(\.status), [.stopped, .completed])
        }
    }
    func testAdaptiveBatchValidationMatchesSubmissionBeforeAnyWork() throws {
        for invalid in ["!!!", "a b c d e f g h i"] {
            try fixture { _, workspace, queue in
                let a = try queue.enqueue(), b = try queue.enqueue()
                let manifest = try JSONSerialization.data(withJSONObject: [
                    ["id": a.id.uuidString, "mode": "literal", "query": "Budget"],
                    ["id": b.id.uuidString, "mode": "adaptive", "query": invalid]
                ])
                XCTAssertThrowsError(try LocalEvidenceBatch.run(LocalEvidenceBatch.decode(manifest),
                    queue: queue, workspace: workspace) { _, _ in XCTFail("invalid manifest must not execute") })
                XCTAssertEqual(try queue.snapshot(), [a, b])
                XCTAssertThrowsError(try LocalEvidenceBatch.decode(manifest))
            }
        }
        let literal = try JSONSerialization.data(withJSONObject: [
            ["id": UUID().uuidString, "mode": "literal", "query": "!!!"]
        ])
        XCTAssertEqual(try LocalEvidenceBatch.decode(literal).count, 1)
    }

}
