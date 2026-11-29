import Foundation
import AgentCore

/// Portable, bounded knowledge task. No model or remote execution authority.
/// The host explicitly selects the workspace; the task never accepts file paths.
public enum LocalEvidenceTask {
    public enum Mode: String, Sendable { case literal, allTerms, adaptive }
    public enum Failure: Error, Equatable { case policyDenied, noEvidence, invalidResult }
    public enum Step: String, Codable, Sendable { case authorize, retrieve, validate }

    public struct Result: Sendable {
        public let report: String
        public let matchingLines: Int
        public let includedLines: Int
        public let completed: [Step]
        public let audit: [AuditEventMetadata]
        public let attemptedModes: [Mode]
        let sourceReport: LocalWorkspaceSearch.Report
    }

    /// Deterministic plan for this particular task, not a general LLM planner.
    public static let plan: [Step] = [.authorize, .retrieve, .validate]

    public static func run(query: String, mode: Mode, workspace: URL) throws -> Result {
        try run(query: query, mode: mode, workspace: workspace, progress: { _ in })
    }

    private struct Retrieval {
        let report: LocalWorkspaceSearch.Report
        let attemptedModes: [Mode]
    }

    static func run(query: String, mode: Mode, workspace: URL,
                    progress: (Step) throws -> Void) throws -> Result {
        let audit = AuditLog()
        let store = LocalWorkspaceStore(directory: workspace, createDirectoryIfMissing: false)
        let retrieval: Retrieval
        do {
            retrieval = try withoutActuallyEscaping(progress) { callback in
                let executor = try LocalReadToolExecutor<Retrieval>(bindings: [
                    .init(intent: .findFile, definition: .init(name: "findFile", requiredDataLevel: .contextualPrivateData,
                        actionRisk: .read, description: "Bounded local workspace evidence search"), invoke: { authorizedQuery in
                        try callback(.authorize)
                        return try retrieve(query: authorizedQuery, mode: mode, store: store, audit: audit, progress: callback)
                    }, releaseText: { $0.report.text })
                ])
                return try executor.execute(.init(userText: query, intent: .findFile,
                    dataClassification: .init(level: .contextualPrivateData, reason: "Owner-selected workspace"),
                    actionRisk: .read, requestedDelegationTarget: .localDevice), audit: audit)
            }
        } catch LocalReadToolExecutor<Retrieval>.Failure.outputTooLarge { throw Failure.invalidResult }
        catch is LocalReadToolExecutor<Retrieval>.Failure { throw Failure.policyDenied }
        try Task.checkCancellation()
        try progress(.validate)
        let report = retrieval.report
        return .init(report: report.text, matchingLines: report.matchingLines,
            includedLines: report.includedLines, completed: plan, audit: audit.metadataSnapshot(),
            attemptedModes: retrieval.attemptedModes, sourceReport: report)
    }

    private static func retrieve(query: String, mode: Mode, store: LocalWorkspaceStore,
                                 audit: AuditLog, progress: (Step) throws -> Void) throws -> Retrieval {
        var history: [LocalEvidencePlanner.Observation] = []
        var attemptedModes: [Mode] = []
        var evidence: LocalWorkspaceSearch.Report?
        // Every proposed action is bounded by the trusted planner. No model
        // output or document contents can supply paths or arbitrary commands.
        for _ in 0..<2 {
            try Task.checkCancellation()
            let action = LocalEvidencePlanner.allowedNext(mode: mode, history: history)
            guard action == .literal || action == .allTerms else { break }
            let report = try LocalWorkspaceSearch.report(query: query,
                mode: action == .literal ? .literal : .allTerms, store: store,
                authorizeMatchedNote: { text in
                    let detection = SensitiveDataDetector().detect(in: text)
                    let classification = DataClassification.effectiveClassification(
                        baseClassification: .init(level: .contextualPrivateData, reason: "Local source note"),
                        detectorResult: detection)
                    let decision = PolicyEngine().decide(.init(privacyMode: .localOnly,
                        dataClassification: classification, actionRisk: .read, requestedDelegationTarget: .localDevice,
                        sensitiveDataFindings: detection.findings))
                    audit.record(.init(type: decision.isAllowed && !decision.requiresApproval ? .policyDecision : .blocked,
                        message: "Local evidence source policy checked.", dataSensitivity: classification.level))
                    guard decision.isAllowed, !decision.requiresApproval else { throw Failure.policyDenied }
                })
            attemptedModes.append(action == .literal ? .literal : .allTerms)
            history.append(.init(action: action, matched: report.matchingLines, included: report.includedLines))
            evidence = report
        }
        guard let report = evidence else { throw Failure.invalidResult }
        try Task.checkCancellation()
        try progress(.retrieve)
        guard report.includedLines > 0 else { throw Failure.noEvidence }
        guard LocalEvidencePlanner.allowedNext(mode: mode, history: history) == .finish,
              report.includedLines <= report.matchingLines,
              report.text.utf8.count <= LocalWorkspaceStore.maximumTextBytes else { throw Failure.invalidResult }
        return Retrieval(report: report, attemptedModes: attemptedModes)
    }
}
