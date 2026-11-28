import XCTest
@testable import AgentCore

final class OfflineModelRouterTests: XCTestCase {
    private typealias Router = OfflineModelRouter
    private struct Runtime: LocalModelRuntime {
        let descriptor: LocalModelRuntimeDescriptor
        let availability: LocalModelRuntimeAvailability
    }
    private func candidate(_ model: Router.Model, roles: Set<Router.Role> = [.classification, .routing, .reasoning, .documentSelection],
                           ready: Bool = true, enabled: Bool = true, licensed: Bool = true, offline: Bool = true,
                           kind: LocalModelExecutionKind? = nil, revision: String? = nil,
                           memory: RuntimeMemoryClass? = nil, capability: Set<LocalModelCapability> = [.classification, .structuredProposal, .textGeneration]) -> Router.Candidate {
        let descriptor = LocalModelRuntimeDescriptor(identifier: model.identifier, modelFamily: "fixture",
            executionKind: kind ?? (model == .apple ? .system : .local), supportedCapabilities: capability,
            maximumDataSensitivity: .contextualPrivateData, contextBudgetClass: .compact,
            memoryBudgetClass: memory ?? model.memoryClass)
        let receipt = model.revision.map { PinnedMLXSnapshot.Receipt(modelID: model.identifier,
            revision: revision ?? $0, fileCount: 1, totalBytes: 123) }
        return .init(model: model, runtime: Runtime(descriptor: descriptor,
            availability: ready ? .available : .unavailable(.modelNotReady)), receipt: receipt,
            qualifiedRoles: roles, ownerEnabled: enabled, licenseApproved: licensed, offlineVerified: offline)
    }
    private func budget(_ profile: DevicePerformanceProfile = .balanced, thermal: DeviceThermalCondition = .nominal,
                        memory: DeviceMemoryCondition = .normal, lowPower: Bool = false) -> DeviceModelBudget {
        DeviceModelGovernor.budget(for: .init(thermal: thermal, memory: memory, batteryPercent: 80,
            isCharging: true, lowPowerMode: lowPower), requestedProfile: profile)
    }
    func testNativeToolsNeverNeedModelEvenAtCriticalResources() {
        XCTAssertEqual(Router.select(role: .nativeTool, sensitivity: .restrictedSensitiveData,
            candidates: [], budget: budget(thermal: .critical)), .native)
    }
    func testClassificationPrefersQualifiedSmallModelAndIgnoresUnqualifiedLabResult() {
        let models = [candidate(.apple), candidate(.lfm350, roles: []), candidate(.qwen3)]
        XCTAssertEqual(Router.select(role: .classification, sensitivity: .publicData, candidates: models, budget: budget()), .model(.qwen3))
        XCTAssertEqual(Router.select(role: .classification, sensitivity: .publicData,
            candidates: [candidate(.apple), candidate(.lfm350), candidate(.qwen3)], budget: budget()), .model(.lfm350))
        XCTAssertEqual(Router.select(role: .routing, sensitivity: .publicData,
            candidates: [candidate(.apple), candidate(.lfm350), candidate(.qwen3)], budget: budget()), .model(.qwen3))
    }
    func testLargeModelOnlyUnderGovernorPerformanceBudget() {
        let models = [candidate(.qwen4b), candidate(.qwen2b)]
        XCTAssertEqual(Router.select(role: .reasoning, sensitivity: .publicData,
            candidates: models + [candidate(.apple)], budget: budget(.performance)), .model(.apple))
        XCTAssertEqual(Router.select(role: .reasoning, sensitivity: .publicData, candidates: models, budget: budget()), .model(.qwen2b))
        XCTAssertEqual(Router.select(role: .reasoning, sensitivity: .publicData, candidates: models, budget: budget(.performance)), .model(.qwen4b))
        XCTAssertEqual(Router.select(role: .reasoning, sensitivity: .publicData, candidates: models, budget: budget(.performance, lowPower: true)), .unavailable)
    }
    func testRejectsWrongPinUnreadyUnlicensedRemoteAndUnderreportedMemory() {
        let invalid = [candidate(.lfm350, ready: false), candidate(.lfm350, enabled: false),
                       candidate(.lfm350, licensed: false), candidate(.lfm350, offline: false),
                       candidate(.lfm350, kind: .delegated), candidate(.lfm350, revision: "wrong"),
                       candidate(.qwen3, memory: .low), candidate(.lfm350, capability: [.textGeneration])]
        for model in invalid {
            XCTAssertEqual(Router.select(role: .routing, sensitivity: .publicData, candidates: [model], budget: budget()), .unavailable)
        }
    }
    func testNoSilentFallbackForUnavailableSemanticTaskOrAmbiguousRegistry() {
        XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData, candidates: [], budget: budget()), .unavailable)
        XCTAssertEqual(Router.select(role: .routing, sensitivity: .publicData,
            candidates: [candidate(.lfm350), candidate(.lfm350)], budget: budget()), .unavailable)
        XCTAssertEqual(Router.select(role: .routing, sensitivity: .highlyPrivateData,
            candidates: [candidate(.apple)], budget: budget()), .unavailable)
        XCTAssertEqual(Router.select(role: .routing, sensitivity: .publicData,
            candidates: [candidate(.lfm350)], budget: budget(memory: .critical)), .unavailable)
    }
    func testCatalogBindsUniquePinnedArtifactsAndDocumentRoles() {
        let models = Router.Model.allCases
        XCTAssertEqual(models.count, 11)
        XCTAssertEqual(Set(models.map(\.identifier)).count, models.count)
        XCTAssertTrue(models.filter { $0 != .apple }.allSatisfy { $0.revision?.count == 40 })
        XCTAssertEqual(Router.Model.qwen4b.identifier, PinnedMLXSnapshot.qwen3text4bResearchModelID)
        XCTAssertFalse(Router.preference(for: .documentSelection).contains(.falcon90))
        XCTAssertFalse(Router.preference(for: .reasoning).contains(.smol135))
    }
}

extension OfflineModelRouterTests {
    func testModesDoNotSilentlySubstituteProviders() {
        let models = [candidate(.apple), candidate(.qwen3)]
        XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData,
            candidates: models, budget: budget(), mode: .appleOnly), .model(.apple))
        XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData,
            candidates: models, budget: budget(), mode: .customOnly), .model(.qwen3))
        XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData,
            candidates: [candidate(.apple)], budget: budget(), mode: .customOnly), .unavailable)
        XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData,
            candidates: [candidate(.qwen3)], budget: budget(), mode: .appleOnly), .unavailable)
        XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData,
            candidates: models, budget: budget(), mode: .nativeOnly), .unavailable)
        for mode in Router.Mode.allCases {
            XCTAssertEqual(Router.select(role: .nativeTool, sensitivity: .publicData,
                candidates: models, budget: budget(), mode: mode), .native)
            XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData,
                candidates: [candidate(.qwen3, kind: .delegated)], budget: budget(), mode: mode), .unavailable)
        }
    }

    func testRouterRejectsInsufficientContextBeforeSelection() {
        let models = [candidate(.apple), candidate(.qwen3)]
        XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData,
            candidates: models, budget: budget(), minimumContextBudgetClass: .standard), .unavailable)
        XCTAssertEqual(Router.select(role: .documentSelection, sensitivity: .publicData,
            candidates: models, budget: budget(), minimumContextBudgetClass: .compact), .model(.apple))
    }
}
