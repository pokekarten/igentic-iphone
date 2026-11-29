import Foundation

/// Local-only role policy. The catalog is not a quality ranking or a claim
/// that a model is installed. No model is loaded or invoked by selection.
public enum OfflineModelRouter {
    /// Owner/task-selected inference boundary. Networked modes belong in a
    /// separate adapter; even an automatic local route cannot delegate.
    public enum Mode: String, CaseIterable, Sendable {
        case nativeOnly, appleOnly, customOnly, onDeviceAutomatic

        var allowedExecutionKinds: Set<LocalModelExecutionKind> {
            switch self {
            case .nativeOnly: []
            case .appleOnly: [.system]
            case .customOnly: [.local]
            case .onDeviceAutomatic: [.system, .local]
            }
        }
    }

    public enum Role: String, CaseIterable, Hashable, Sendable {
        case nativeTool, classification, routing, documentSelection, summary, reasoning

        var capability: LocalModelCapability? {
            switch self {
            case .nativeTool: nil
            case .classification: .classification
            case .routing, .documentSelection: .structuredProposal
            case .summary: .summarization
            case .reasoning: .textGeneration
            }
        }
    }

    public enum Model: String, CaseIterable, Hashable, Sendable {
        case apple, falcon90, smol135, granite350, lfm350, qwen3, qwen35, miniCPM5, lfm12, qwen2b, qwen4b

        public var identifier: String {
            switch self {
            case .apple: AppleFoundationModelsRuntime().descriptor.identifier
            case .falcon90: PinnedMLXSnapshot.falcon90ResearchModelID
            case .smol135: PinnedMLXSnapshot.smol135ResearchModelID
            case .granite350: PinnedMLXSnapshot.granite350ResearchModelID
            case .lfm350: PinnedMLXSnapshot.lfmResearchModelID
            case .qwen3: PinnedMLXSnapshot.modelID
            case .qwen35: PinnedMLXSnapshot.qwen35ResearchModelID
            case .miniCPM5: PinnedMLXSnapshot.miniCPM5ResearchModelID
            case .lfm12: PinnedMLXSnapshot.lfm12ResearchModelID
            case .qwen2b: PinnedMLXSnapshot.qwen2bResearchModelID
            case .qwen4b: PinnedMLXSnapshot.qwen3text4bResearchModelID
            }
        }

        public var revision: String? {
            switch self {
            case .apple: nil
            case .falcon90: PinnedMLXSnapshot.falcon90ResearchRevision
            case .smol135: PinnedMLXSnapshot.smol135ResearchRevision
            case .granite350: PinnedMLXSnapshot.granite350ResearchRevision
            case .lfm350: PinnedMLXSnapshot.lfmResearchRevision
            case .qwen3: PinnedMLXSnapshot.revision
            case .qwen35: PinnedMLXSnapshot.qwen35ResearchRevision
            case .miniCPM5: PinnedMLXSnapshot.miniCPM5ResearchRevision
            case .lfm12: PinnedMLXSnapshot.lfm12ResearchRevision
            case .qwen2b: PinnedMLXSnapshot.qwen2bResearchRevision
            case .qwen4b: PinnedMLXSnapshot.qwen3text4bResearchRevision
            }
        }

        /// Expected manifest metadata, not proof of verification. Actual
        /// bytes must still be reverified under the runtime's load lease.
        var artifactMetadata: (fileCount: Int, totalBytes: Int64)? {
            let entries: [PinnedMLXSnapshot.Entry]
            switch self {
            case .apple: return nil
            case .falcon90: entries = PinnedMLXSnapshot.falcon90ResearchFiles
            case .smol135: entries = PinnedMLXSnapshot.smol135ResearchFiles
            case .granite350: entries = PinnedMLXSnapshot.granite350ResearchFiles
            case .lfm350: entries = PinnedMLXSnapshot.lfmResearchFiles
            case .qwen3: entries = PinnedMLXSnapshot.qwenFiles
            case .qwen35: entries = PinnedMLXSnapshot.qwen35ResearchFiles
            case .miniCPM5: entries = PinnedMLXSnapshot.miniCPM5ResearchFiles
            case .lfm12: entries = PinnedMLXSnapshot.lfm12ResearchFiles
            case .qwen2b: entries = PinnedMLXSnapshot.qwen2bResearchFiles
            case .qwen4b: entries = PinnedMLXSnapshot.qwen3text4bResearchFiles
            }
            return (entries.count, entries.reduce(Int64(0)) { $0 + $1.bytes })
        }

        /// Provisional conservative classes, not guaranteed runtime budgets.
        public var memoryClass: RuntimeMemoryClass {
            switch self {
            case .falcon90, .smol135, .granite350, .lfm350: .low
            case .apple, .qwen3, .qwen35, .miniCPM5, .lfm12, .qwen2b: .moderate
            case .qwen4b: .high
            }
        }

        public func verifyArtifact(directory: URL) -> Result<PinnedMLXSnapshot.Receipt, PinnedMLXSnapshot.Rejection>? {
            switch self {
            case .apple: nil
            case .falcon90: PinnedMLXSnapshot.verifyFalcon90Research(directory: directory)
            case .smol135: PinnedMLXSnapshot.verifySmol135Research(directory: directory)
            case .granite350: PinnedMLXSnapshot.verifyGranite350Research(directory: directory)
            case .lfm350: PinnedMLXSnapshot.verifyLFM25Research(directory: directory)
            case .qwen3: PinnedMLXSnapshot.verifyQwen3(directory: directory)
            case .qwen35: PinnedMLXSnapshot.verifyQwen35Research(directory: directory)
            case .miniCPM5: PinnedMLXSnapshot.verifyMiniCPM5Research(directory: directory)
            case .lfm12: PinnedMLXSnapshot.verifyLFM12Research(directory: directory)
            case .qwen2b: PinnedMLXSnapshot.verifyQwen2BResearch(directory: directory)
            case .qwen4b: PinnedMLXSnapshot.verifyQwen3Text4BResearch(directory: directory)
            }
        }
    }

    /// In-process admission evidence supplied by trusted native code, not
    /// by model output, downloaded metadata or external requests. The caller
    /// must reverify the actual artifact at load and bind role qualification
    /// to the exact runtime/OS/template. This is not a signed evidence store.
    public struct Candidate: Sendable {
        public let model: Model
        public let runtime: any LocalModelRuntime
        public let receipt: PinnedMLXSnapshot.Receipt?
        public let qualifiedRoles: Set<Role>
        public let ownerEnabled: Bool
        public let licenseApproved: Bool
        public let offlineVerified: Bool

        public init(model: Model, runtime: any LocalModelRuntime, receipt: PinnedMLXSnapshot.Receipt? = nil,
                    qualifiedRoles: Set<Role>, ownerEnabled: Bool, licenseApproved: Bool, offlineVerified: Bool) {
            self.model = model; self.runtime = runtime; self.receipt = receipt
            self.qualifiedRoles = qualifiedRoles; self.ownerEnabled = ownerEnabled
            self.licenseApproved = licenseApproved; self.offlineVerified = offlineVerified
        }
    }

    public enum Selection: Equatable, Sendable {
        case native, model(Model), unavailable
    }

    /// Preference order is a hypothesis for qualification, not an assertion
    /// of measured quality. A model not listed for a role cannot be selected.
    public static func preference(for role: Role) -> [Model] {
        switch role {
        case .nativeTool: []
        case .classification: [.lfm350, .qwen3, .granite350, .apple, .falcon90, .smol135]
        case .routing: [.qwen3, .apple, .qwen35, .miniCPM5, .lfm350, .granite350, .falcon90, .lfm12]
        case .documentSelection: [.apple, .qwen3, .lfm12, .qwen35, .qwen2b, .qwen4b]
        case .summary: [.apple, .lfm12, .qwen2b, .qwen4b, .qwen3, .miniCPM5, .lfm350]
        case .reasoning: [.apple, .qwen4b, .qwen2b, .lfm12, .qwen35, .qwen3]
        }
    }

    public static func select(role: Role, sensitivity: DataSensitivityLevel,
                              candidates: [Candidate], budget: DeviceModelBudget,
                              mode: Mode = .onDeviceAutomatic,
                              minimumContextBudgetClass: LocalModelContextBudgetClass = .compact) -> Selection {
        guard let capability = role.capability else { return .native }
        guard mode != .nativeOnly else { return .unavailable }
        // Highly private inputs need separate authorization, not a router grant.
        guard sensitivity <= .contextualPrivateData, Set(candidates.map(\.model)).count == candidates.count,
              candidates.count <= Model.allCases.count else { return .unavailable }
        for model in preference(for: role) {
            guard let c = candidates.first(where: { $0.model == model }), c.ownerEnabled,
                  c.licenseApproved, c.offlineVerified, c.qualifiedRoles.contains(role),
                  c.runtime.descriptor.identifier == model.identifier,
                  c.runtime.descriptor.executionKind == (model == .apple ? .system : .local),
                  c.runtime.descriptor.memoryBudgetClass >= model.memoryClass,
                  budget.admit(c.runtime.descriptor) == .allowed,
                  c.runtime.assess(.init(capability: capability, dataSensitivity: sensitivity,
                      allowedExecutionKinds: mode.allowedExecutionKinds,
                      minimumContextBudgetClass: minimumContextBudgetClass)).isAccepted
            else { continue }
            if model == .apple {
                guard c.receipt == nil else { continue }
            } else {
                guard let receipt = c.receipt, receipt.modelID == model.identifier,
                      receipt.revision == model.revision, let expected = model.artifactMetadata,
                      receipt.fileCount == expected.fileCount, receipt.totalBytes == expected.totalBytes else { continue }
            }
            return .model(model)
        }
        return .unavailable
    }
}
