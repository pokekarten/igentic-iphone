import Foundation

/// Read-only model-export catalog. Byte verification is not license approval,
/// routing qualification, installation, inference or deletion authorization.
public enum LocalModelMigrationCatalog {
    public enum Scope: String, Codable, Sendable {
        case existingBoundedDiagnostic, researchOnly
    }

    public struct Descriptor: Equatable, Codable, Sendable {
        public let key: Pin
        public let modelID: String
        public let revision: String
        public let fileCount: Int
        public let totalBytes: Int64
        public let scope: Scope
    }

    public enum Pin: String, CaseIterable, Codable, Sendable {
        case qwen3 = "qwen3-0.6b"
        case lfm350 = "lfm2.5-350m"
        case qwen35 = "qwen3.5-0.8b"
        case granite350 = "granite-350m"
        case miniCPM5 = "minicpm5-1b"
        case falcon90 = "falcon-90m"
        case smol135 = "smollm-135m"
        case lfm12 = "lfm2.5-1.2b"
        case qwen2b = "qwen3.5-2b"
        case qwen35FourB = "qwen3.5-4b"
        case qwen3TextFourB = "qwen3-4b-text"

        var manifest: (modelID: String, revision: String, files: [PinnedMLXSnapshot.Entry]) {
            switch self {
            case .qwen3: (PinnedMLXSnapshot.modelID, PinnedMLXSnapshot.revision, PinnedMLXSnapshot.qwenFiles)
            case .lfm350: (PinnedMLXSnapshot.lfmResearchModelID, PinnedMLXSnapshot.lfmResearchRevision, PinnedMLXSnapshot.lfmResearchFiles)
            case .qwen35: (PinnedMLXSnapshot.qwen35ResearchModelID, PinnedMLXSnapshot.qwen35ResearchRevision, PinnedMLXSnapshot.qwen35ResearchFiles)
            case .granite350: (PinnedMLXSnapshot.granite350ResearchModelID, PinnedMLXSnapshot.granite350ResearchRevision, PinnedMLXSnapshot.granite350ResearchFiles)
            case .miniCPM5: (PinnedMLXSnapshot.miniCPM5ResearchModelID, PinnedMLXSnapshot.miniCPM5ResearchRevision, PinnedMLXSnapshot.miniCPM5ResearchFiles)
            case .falcon90: (PinnedMLXSnapshot.falcon90ResearchModelID, PinnedMLXSnapshot.falcon90ResearchRevision, PinnedMLXSnapshot.falcon90ResearchFiles)
            case .smol135: (PinnedMLXSnapshot.smol135ResearchModelID, PinnedMLXSnapshot.smol135ResearchRevision, PinnedMLXSnapshot.smol135ResearchFiles)
            case .lfm12: (PinnedMLXSnapshot.lfm12ResearchModelID, PinnedMLXSnapshot.lfm12ResearchRevision, PinnedMLXSnapshot.lfm12ResearchFiles)
            case .qwen2b: (PinnedMLXSnapshot.qwen2bResearchModelID, PinnedMLXSnapshot.qwen2bResearchRevision, PinnedMLXSnapshot.qwen2bResearchFiles)
            case .qwen35FourB: (PinnedMLXSnapshot.qwen4bResearchModelID, PinnedMLXSnapshot.qwen4bResearchRevision, PinnedMLXSnapshot.qwen4bResearchFiles)
            case .qwen3TextFourB: (PinnedMLXSnapshot.qwen3text4bResearchModelID, PinnedMLXSnapshot.qwen3text4bResearchRevision, PinnedMLXSnapshot.qwen3text4bResearchFiles)
            }
        }

        public var descriptor: Descriptor {
            let pin = manifest
            return .init(key: self, modelID: pin.modelID, revision: pin.revision,
                         fileCount: pin.files.count, totalBytes: pin.files.reduce(0) { $0 + $1.bytes },
                         scope: self == .qwen3 ? .existingBoundedDiagnostic : .researchOnly)
        }

        /// Rehash a stable, explicitly selected export against the compiled pin.
        /// Unsupported hosts fail closed, never claiming size-only success.
        public func verifyExport(directory: URL) -> Result<PinnedMLXSnapshot.Receipt, PinnedMLXSnapshot.Rejection> {
            let pin = manifest
            return PinnedMLXSnapshot.verify(directory: directory, entries: pin.files).map {
                .init(modelID: pin.modelID, revision: pin.revision,
                      fileCount: pin.files.count, totalBytes: $0)
            }
        }
    }

    public static var descriptors: [Descriptor] { Pin.allCases.map(\.descriptor) }
}
