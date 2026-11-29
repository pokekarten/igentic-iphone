import XCTest
@testable import iGenticApp

final class AgentLoopLocalTaskJournalTests: XCTestCase {
    @MainActor
    func testRealCompositionPersistsOnlyMetadata() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("task.json")
        let journal = AgentLoopLocalTaskJournal(url: url)
        let result = try await journal.run { checkpoint in
            await AgentLoopLocalTaskController().run(goal: .basic, readStatus: {
                .init(batteryFraction: 0.4, lowPowerModeEnabled: false, osVersion: "27")
            }, checkModel: { false }, recognize: { ["Synthetic Cedar"] }, select: { _ in [1] },
                elapsed: { 1 }, checkpoint: checkpoint)
        }
        XCTAssertEqual(result.outcome, .completed)
        let persisted = try XCTUnwrap(AgentLoopLocalTaskJournal(url: url).snapshot())
        XCTAssertEqual(persisted.status, .completed)
        XCTAssertEqual(persisted.stages, [.diagnostics, .document])
        let bytes = try Data(contentsOf: url)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("Cedar"))
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    @MainActor
    func testInvalidTerminalRequiresExplicitFreshRestart() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("task.json")
        let journal = AgentLoopLocalTaskJournal(url: url)
        do {
            _ = try await journal.run { checkpoint in
                do { try checkpoint(.diagnostics) } catch {
                    XCTFail("checkpoint failed")
                    return .init(outcome: .journalFailed, completed: [], localDiagnostics: nil, localExcerpts: [])
                }
                return .init(outcome: .completed, completed: [.diagnostics],
                             localDiagnostics: "Synthetic", localExcerpts: ["Synthetic"])
            }
            XCTFail("invalid terminal must fail")
        } catch { XCTAssertEqual(error as? AgentLoopLocalTaskJournal.Failure, .invalid) }
        let interrupted = try XCTUnwrap(journal.snapshot())
        XCTAssertEqual(interrupted.status, .running)
        do {
            _ = try await journal.run { _ in
                XCTFail("must not execute"); return .init(outcome: .cancelled, completed: [], localDiagnostics: nil, localExcerpts: [])
            }
            XCTFail("restart required")
        } catch { XCTAssertEqual(error as? AgentLoopLocalTaskJournal.Failure, .recoveryRequired) }
        let result = try await journal.run(restartID: interrupted.id) { _ in
            .init(outcome: .cancelled, completed: [], localDiagnostics: nil, localExcerpts: [])
        }
        XCTAssertEqual(result.outcome, .cancelled)
        let fresh = try XCTUnwrap(journal.snapshot())
        XCTAssertNotEqual(fresh.id, interrupted.id)
        XCTAssertEqual(fresh.status, .stopped)
        XCTAssertTrue(fresh.stages.isEmpty)
    }

    @MainActor
    func testInvalidOrderAndBusyLeaseFailClosed() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("task.json")
        let journal = AgentLoopLocalTaskJournal(url: url)
        _ = try await journal.run { checkpoint in
            do {
                _ = try AgentLoopLocalTaskJournal(url: url).snapshot()
                XCTFail("busy lease required")
            } catch { XCTAssertEqual(error as? AgentLoopLocalTaskJournal.Failure, .busy) }
            do { try checkpoint(.document); XCTFail("invalid order") }
            catch { XCTAssertEqual(error as? AgentLoopLocalTaskJournal.Failure, .invalid) }
            return .init(outcome: .journalFailed, completed: [], localDiagnostics: nil, localExcerpts: [])
        }
        XCTAssertEqual(try journal.snapshot()?.status, .stopped)
    }

    @MainActor
    func testUnsafeJournalAndExplicitAbandonment() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("task.json")
        let journal = AgentLoopLocalTaskJournal(url: url)
        XCTAssertEqual(mkfifo(url.path, 0o600), 0)
        XCTAssertThrowsError(try journal.snapshot())
        try FileManager.default.removeItem(at: url)
        let record = AgentLoopLocalTaskJournal.Record(schema: 1, id: UUID(), status: .running,
                                                       stages: [.diagnostics])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(record).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        XCTAssertThrowsError(try journal.abandon(id: UUID()))
        try journal.abandon(id: record.id)
        XCTAssertEqual(try journal.snapshot()?.status, .stopped)
        XCTAssertEqual(try journal.snapshot()?.stages, [.diagnostics])
        let alias = dir.appendingPathComponent("alias.json")
        try FileManager.default.linkItem(at: url, to: alias)
        XCTAssertThrowsError(try journal.snapshot())
    }

}

extension AgentLoopLocalTaskJournalTests {
    @MainActor
    func testKeywordTaskWorksWithoutModelAndCorrelatesTwoAttempts() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        var calls = 0
        func run(_ keywords: [String]) async throws -> AgentLoopLocalTaskController.Result {
            try await AgentLoopLocalTaskController.runKeywordTask(journal: journal, keywords: keywords,
                readStatus: { .init(batteryFraction: 0.4, lowPowerModeEnabled: false, osVersion: "27") },
                checkModel: { false }, recognize: { calls += 1; return ["Ort: Zeder", "Beginn: 14:30"] }, elapsed: { 1 })
        }
        let invalid = try await run(["---"])
        XCTAssertNil(invalid.attemptID)
        XCTAssertNil(try journal.snapshot())
        XCTAssertEqual(calls, 0)
        let first = try await run(["Ort", "Beginn"])
        XCTAssertEqual(first.outcome, .completed)
        XCTAssertEqual(first.localExcerpts, ["Ort: Zeder", "Beginn: 14:30"])
        XCTAssertEqual(first.attemptID, try journal.snapshot()?.id)
        let second = try await run(["Ort", "Ende"])
        XCTAssertEqual(second.outcome, .documentFailed)
        XCTAssertNil(second.localDiagnostics)
        XCTAssertTrue(second.localExcerpts.isEmpty)
        XCTAssertNotEqual(first.attemptID, second.attemptID)
        XCTAssertEqual(second.attemptID, try journal.snapshot()?.id)
        XCTAssertEqual(try journal.snapshot()?.status, .stopped)
        XCTAssertEqual(calls, 2)
    }
}

extension AgentLoopLocalTaskJournalTests {
    @MainActor
    func testPrecancelledRunDoesNotCreateJournalDirectory() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        await Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try await journal.run { _ in
                    XCTFail("Cancelled run must not execute")
                    return .init(outcome: .cancelled, completed: [], localDiagnostics: nil, localExcerpts: [])
                }
                XCTFail("Expected cancellation")
            } catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
        }.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
    }
}
