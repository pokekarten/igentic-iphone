import Foundation
import AgentCore

/// Bounded extractive note overview, not an abstractive model summary.
/// The owner supplies a note name, never a path. Reads use the existing store.
public enum LocalNoteExcerpt {
    public enum Failure: Error, Equatable { case missingNote, noEvidence, policyDenied }

    public struct Result: Sendable {
        public let report: String
        public let includedLines: Int
        public let nonemptyLines: Int
    }

    public static func run(name: String, workspace: URL) throws -> Result {
        let store = LocalWorkspaceStore(directory: workspace, createDirectoryIfMissing: false)
        let audit = AuditLog()
        let executor = try LocalReadToolExecutor<Result>(bindings: [
            .init(intent: .summarizeNote, definition: .init(name: "summarizeNote",
                requiredDataLevel: .contextualPrivateData, actionRisk: .read,
                description: "Bounded extractive local note overview"), invoke: { authorizedName in
                guard let text = try store.read(name: authorizedName) else { throw Failure.missingNote }
                // Classify the complete input note, including omitted lines.
                let classification = DataClassification.effectiveClassification(
                    baseClassification: .init(level: .contextualPrivateData, reason: "Local source note"),
                    detectorResult: SensitiveDataDetector().detect(in: text))
                let decision = PolicyEngine().decide(.init(privacyMode: .localOnly,
                    dataClassification: classification, actionRisk: .read, requestedDelegationTarget: .localDevice))
                audit.record(.init(type: decision.isAllowed && !decision.requiresApproval ? .policyDecision : .blocked,
                    message: "Local note input policy checked.", dataSensitivity: classification.level))
                guard decision.isAllowed, !decision.requiresApproval else { throw Failure.policyDenied }
                var count = 0
                var lines: [String] = []
                for (index, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
                    try Task.checkCancellation()
                    guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    count += 1
                    guard lines.count < LocalWorkspaceSearch.maximumReportLines,
                          line.utf8.count <= LocalWorkspaceSearch.maximumReportLineBytes else { continue }
                    lines.append("[\(authorizedName):\(index + 1)] \(line)")
                }
                guard !lines.isEmpty else { throw Failure.noEvidence }
                let header = "Lokale Notizübersicht (Originalzeilen, keine KI-Zusammenfassung)\nEnthalten: \(lines.count) von \(count) nichtleeren Zeilen; ausgelassen: \(count - lines.count).\n"
                return Result(report: header + lines.joined(separator: "\n"), includedLines: lines.count, nonemptyLines: count)
            }, releaseText: { $0.report })
        ])
        do {
            return try executor.execute(.init(userText: name, intent: .summarizeNote,
                dataClassification: .init(level: .contextualPrivateData, reason: "Owner-selected note"),
                actionRisk: .read, requestedDelegationTarget: .localDevice), audit: audit)
        } catch is LocalReadToolExecutor<Result>.Failure { throw Failure.policyDenied }
    }
}
