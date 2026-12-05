import Foundation
import XCTest
@testable import AgentCore
@testable import iGenticApp

final class OfflineModelTaskTests: XCTestCase {
    private typealias Router = OfflineModelRouter
    private typealias Controller = AgentLoopLocalTaskController
    private struct Runtime: LocalModelRuntime {
        let descriptor: LocalModelRuntimeDescriptor
        let availability: LocalModelRuntimeAvailability = .available
    }
    @MainActor
    private func provider(_ model: Router.Model, qualified: Bool = true,
                          receiptBytes: Int64? = nil,
                          select: @escaping @MainActor (String, [String]) async throws -> [Int]) -> Controller.DocumentProvider {
        let descriptor = LocalModelRuntimeDescriptor(identifier: model.identifier, modelFamily: "fixture",
            executionKind: model == .apple ? .system : .local, supportedCapabilities: [.structuredProposal],
            maximumDataSensitivity: .contextualPrivateData, contextBudgetClass: .compact,
            memoryBudgetClass: model.memoryClass)
        let receipt = model.revision.map { PinnedMLXSnapshot.Receipt(modelID: model.identifier,
            revision: $0, fileCount: model.artifactMetadata!.fileCount,
            totalBytes: receiptBytes ?? model.artifactMetadata!.totalBytes) }
        return .init(candidate: .init(model: model, runtime: Runtime(descriptor: descriptor), receipt: receipt,
            qualifiedRoles: qualified ? [.documentSelection] : [], ownerEnabled: true,
            licenseApproved: true, offlineVerified: true), select: select)
    }
    private func budget(_ thermal: DeviceThermalCondition = .nominal) -> DeviceModelBudget {
        DeviceModelGovernor.budget(for: .init(thermal: thermal, memory: .normal,
            batteryPercent: 80, isCharging: false, lowPowerMode: false))
    }
    @MainActor
    private func run(_ journal: AgentLoopLocalTaskJournal, providers: [Controller.DocumentProvider],
                     budget: @escaping @MainActor () -> DeviceModelBudget,
                     recognize: @escaping @MainActor () async throws -> [String]) async throws -> Controller.Result {
        try await Controller.runModelTask(journal: journal, focus: "Wo ist der Treffpunkt?", providers: providers,
            budget: budget, readStatus: { .init(batteryFraction: 0.8, lowPowerModeEnabled: false, osVersion: "27") },
            checkModel: { false }, recognize: recognize, elapsed: { 1 })
    }
    @MainActor
    func testQualifiedCustomAdapterRunsExistingJournaledTaskWithoutApple() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let apple = provider(.apple, qualified: false) { _, _ in XCTFail("unqualified Apple"); return [] }
        var calls = 0
        let qwen = provider(.qwen3) { focus, lines in
            calls += 1
            XCTAssertEqual(focus, "Wo ist der Treffpunkt?")
            XCTAssertEqual(lines, ["Ort: Zeder", "Beginn: 14:30"])
            return [1]
        }
        let result = try await run(journal, providers: [apple, qwen], budget: { self.budget() },
            recognize: { ["Ort: Zeder", "Beginn: 14:30"] })
        XCTAssertEqual(result.outcome, .completed)
        XCTAssertEqual(result.localExcerpts, ["Ort: Zeder"])
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(result.attemptID, try journal.snapshot()?.id)
        XCTAssertEqual(try journal.snapshot()?.status, .completed)
    }
    @MainActor
    func testNoProviderMeansNoReadOrJournalAndNoSemanticDowngrade() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let result = try await run(journal, providers: [], budget: { self.budget() }, recognize: {
            XCTFail("OCR must not start"); return []
        })
        XCTAssertEqual(result.outcome, .modelUnavailable)
        XCTAssertNil(result.attemptID)
        XCTAssertNil(try journal.snapshot())
    }
    @MainActor
    func testRejectedSelectionNeverCallsAnotherProviderOrPublishesPartialReport() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let apple = provider(.apple) { _, _ in [99] }
        let qwen = provider(.qwen3) { _, _ in XCTFail("no retry"); return [1] }
        let result = try await run(journal, providers: [apple, qwen], budget: { self.budget() },
            recognize: { ["Ort: Zeder"] })
        XCTAssertEqual(result.outcome, .documentFailed)
        XCTAssertNil(result.localDiagnostics)
        XCTAssertTrue(result.localExcerpts.isEmpty)
        XCTAssertEqual(try journal.snapshot()?.status, .stopped)
    }
    @MainActor
    func testResourceChangeAfterOCRPreventsInference() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        var thermal = DeviceThermalCondition.nominal
        let qwen = provider(.qwen3) { _, _ in XCTFail("resource gate must stop inference"); return [] }
        let result = try await run(journal, providers: [qwen], budget: { self.budget(thermal) }, recognize: {
            thermal = .critical; return ["Ort: Zeder"]
        })
        XCTAssertEqual(result.outcome, .documentFailed)
        XCTAssertNil(result.localDiagnostics)
        XCTAssertEqual(try journal.snapshot()?.status, .stopped)
    }
}

extension OfflineModelTaskTests {
    @MainActor
    func testCustomOnlyDoesNotReadOrJournalWhenOnlyAppleIsReady() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let apple = provider(.apple) { _, _ in XCTFail("Apple disabled by mode"); return [] }
        let result = try await Controller.runModelTask(journal: journal, focus: "Ort", providers: [apple],
            mode: .customOnly, budget: { self.budget() }, readStatus: {
                XCTFail("no native reads for rejected semantic task")
                return .init(batteryFraction: 0.8, lowPowerModeEnabled: false, osVersion: "27")
            }, checkModel: { false }, recognize: { XCTFail("no OCR"); return [] }, elapsed: { 1 })
        XCTAssertEqual(result.outcome, .modelUnavailable)
        XCTAssertNil(result.attemptID)
        XCTAssertNil(try journal.snapshot())
    }

    @MainActor
    func testCustomOnlyUsesCustomProviderWhenBothAreReady() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let apple = provider(.apple) { _, _ in XCTFail("Apple disabled by mode"); return [] }
        var invoked = 0
        let qwen = provider(.qwen3) { _, _ in invoked += 1; return [1] }
        let result = try await Controller.runModelTask(journal: journal, focus: "Ort", providers: [apple, qwen],
            mode: .customOnly, budget: { self.budget() }, readStatus: {
                .init(batteryFraction: 0.8, lowPowerModeEnabled: false, osVersion: "27")
            }, checkModel: { false }, recognize: { ["Ort: Zeder"] }, elapsed: { 1 })
        XCTAssertEqual(invoked, 1)
        XCTAssertEqual(result.outcome, .completed)
        XCTAssertEqual(result.localExcerpts, ["Ort: Zeder"])
        XCTAssertEqual(result.attemptID, try journal.snapshot()?.id)
    }
}


extension OfflineModelTaskTests {
    @MainActor
    func testIncompleteModelReceiptStopsBeforeReadingOrJournaling() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let qwen = provider(.qwen3, receiptBytes: 123) { _, _ in
            XCTFail("Incomplete artifact must not reach inference"); return []
        }
        let result = try await run(journal, providers: [qwen], budget: { self.budget() }, recognize: {
            XCTFail("Incomplete artifact must not trigger OCR"); return []
        })
        XCTAssertEqual(result.outcome, .modelUnavailable)
        XCTAssertNil(result.attemptID)
        XCTAssertNil(try journal.snapshot())
    }
}
