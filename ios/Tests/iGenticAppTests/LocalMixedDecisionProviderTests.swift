import Foundation
import XCTest
@testable import AgentCore
@testable import iGenticApp

final class LocalMixedDecisionProviderTests: XCTestCase {
    typealias Planner = LocalMixedReadPlan
    typealias Router = OfflineModelRouter
    struct Runtime: LocalModelRuntime {
        let descriptor: LocalModelRuntimeDescriptor
        let availability: LocalModelRuntimeAvailability = .available
    }
    @MainActor
    private func candidate(_ model: Router.Model, qualified: Bool = true, bytes: Int64? = nil,
                           provider: Planner.DecisionProvider) -> Planner.QualifiedProvider {
        let descriptor = LocalModelRuntimeDescriptor(identifier: model.identifier, modelFamily: "fixture",
            executionKind: model == .apple ? .system : .local, supportedCapabilities: [.structuredProposal],
            maximumDataSensitivity: .contextualPrivateData, contextBudgetClass: .compact,
            memoryBudgetClass: model.memoryClass)
        let receipt = model.revision.map { PinnedMLXSnapshot.Receipt(modelID: model.identifier, revision: $0,
            fileCount: model.artifactMetadata!.fileCount, totalBytes: bytes ?? model.artifactMetadata!.totalBytes) }
        return .init(candidate: .init(model: model, runtime: Runtime(descriptor: descriptor), receipt: receipt,
            qualifiedRoles: qualified ? [.routing] : [], ownerEnabled: true, licenseApproved: true, offlineVerified: true), provider: provider)
    }
    private static func budget(_ thermal: DeviceThermalCondition = .nominal) -> DeviceModelBudget {
        DeviceModelGovernor.budget(for: .init(thermal: thermal, memory: .normal, batteryPercent: 80, isCharging: false, lowPowerMode: false))
    }
    @MainActor
    func testQualifiedCustomProviderPlansAndContinuesActualReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        var calls = 0
        let qwen = candidate(.qwen3, provider: .init(admitted: { true }, propose: { goal, query, note, summary in
            calls += 1; XCTAssertEqual([goal, query, note], ["Budget", "Budget", "a"]); XCTAssertNil(summary)
            return [.search, .note]
        }, decide: { _, observation, next in
            calls += 1; XCTAssertEqual(observation.included, 1); XCTAssertEqual(next, .note); return .proceed
        }))
        let apple = candidate(.apple, provider: .init(admitted: { true }, propose: { _, _, _, _ in XCTFail("Apple excluded"); return [] }, decide: { _, _, _ in XCTFail("Apple excluded"); return .finish }))
        let provider = Planner.selectProvider([apple, qwen], mode: .customOnly, budget: { Self.budget() })
        let plan = try await Planner.prepareUsingProvider(goal: "Budget", query: "Budget", note: "a", useHistory: false,
            history: .init(directory: root.appendingPathComponent("history")), provider: provider, elapsed: { 0 })
        let outcome = try await Planner.executeUsingProvider(plan, workspace: root, confirmedByOwner: true, provider: provider, elapsed: { 0 })
        XCTAssertEqual(outcome.receipt.completed, [.search, .note]); XCTAssertEqual(calls, 2)
        XCTAssertTrue(outcome.reports[0].hasSuffix("[a:1] Budget 42"))
    }
    @MainActor
    func testQualificationAndLiveBudgetPreventInferenceWithoutFallback() async throws {
        let never = Planner.DecisionProvider(admitted: { true }, propose: { _, _, _, _ in XCTFail("rejected provider"); return [] }, decide: { _, _, _ in XCTFail("rejected provider"); return .finish })
        XCTAssertNil(Planner.selectProvider([candidate(.qwen3, qualified: false, provider: never)], mode: .customOnly, budget: { Self.budget() }))
        XCTAssertNil(Planner.selectProvider([candidate(.qwen3, bytes: 1, provider: never)], mode: .customOnly, budget: { Self.budget() }))
        var thermal = DeviceThermalCondition.nominal
        let qwen = candidate(.qwen3, provider: never)
        let lfm = candidate(.lfm350, provider: never)
        let provider = Planner.selectProvider([qwen, lfm], mode: .customOnly, budget: { Self.budget(thermal) })
        XCTAssertNotNil(provider)
        thermal = .serious // only low memory LFM now fits; do not silently reroute
        do {
            _ = try await Planner.prepareUsingProvider(goal: "Budget", query: "Budget", note: "a", useHistory: false, history: .init(), provider: provider, elapsed: { 0 })
            XCTFail("changed budget accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .unavailable) }
        let single = try await Planner.prepareUsingProvider(goal: "Budget", query: "Budget", note: "", useHistory: false, history: .init(), provider: nil, elapsed: { 0 })
        XCTAssertEqual(single.operations, [.search])
    }
    @MainActor
    func testProviderOutputCannotExpandScopeAndLateAdmissionFails() async throws {
        var admitted = true
        let provider = Planner.DecisionProvider(admitted: { admitted }, propose: { _, _, _, _ in
            admitted = false; return [.search]
        }, decide: { _, _, _ in .finish })
        do {
            _ = try await Planner.prepareUsingProvider(goal: "Budget", query: "Budget", note: "a", useHistory: false, history: .init(), provider: provider, elapsed: { 0 })
            XCTFail("late admission accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .unavailable) }
        let duplicate = Planner.DecisionProvider(admitted: { true }, propose: { _, _, _, _ in [.note, .note] }, decide: { _, _, _ in .finish })
        do {
            _ = try await Planner.prepareUsingProvider(goal: "Budget", query: "Budget", note: "a", useHistory: false, history: .init(), provider: duplicate, elapsed: { 0 })
            XCTFail("invalid proposal accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .invalidProposal) }
    }
}
