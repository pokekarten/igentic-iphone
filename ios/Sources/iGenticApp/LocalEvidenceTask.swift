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
    }

    /// Deterministic plan for this particular task, not a general LLM planner.
    public static let plan: [Step] = [.authorize, .retrieve, .validate]

    public static func run(query: String, mode: Mode, workspace: URL) throws -> Result {
        try run(query: query, mode: mode, workspace: workspace, progress: { _ in })
    }

    static func run(query: String, mode: Mode, workspace: URL,
                    progress: (Step) throws -> Void) throws -> Result {
        let store = LocalWorkspaceStore(directory: workspace, createDirectoryIfMissing: false)
        try Task.checkCancellation()
        let audit = AuditLog()
        let registry = ToolRegistry(tools: [.init(name: "findFile", requiredDataLevel: .contextualPrivateData,
            actionRisk: .read, description: "Bounded local workspace evidence search")])
        let kernel = AgentKernel(auditLog: audit, toolRegistry: registry)
        let response = kernel.handle(.init(userText: query, intent: .findFile,
            dataClassification: .init(level: .contextualPrivateData, reason: "Owner-selected workspace"),
            actionRisk: .read, requestedDelegationTarget: .localDevice), privacyMode: .localOnly)
        guard response.policyDecision.isAllowed, !response.policyDecision.requiresApproval,
              response.approvalStatus == .notRequired,
              case .localTool(let tool, _) = response.route, tool == "findFile" else {
            throw Failure.policyDenied
        }
        try Task.checkCancellation()
        try progress(.authorize)
        // Broaden only a genuine zero-match result with explicit opt-in.
        var attemptedModes: [Mode] = [mode == .allTerms ? .allTerms : .literal]
        var report = try LocalWorkspaceSearch.report(query: query,
            mode: mode == .allTerms ? .allTerms : .literal, store: store)
        if mode == .adaptive && report.matchingLines == 0 {
            try Task.checkCancellation()
            attemptedModes.append(.allTerms)
            report = try LocalWorkspaceSearch.report(query: query, mode: .allTerms, store: store)
        }
        try Task.checkCancellation()
        try progress(.retrieve)
        guard report.includedLines > 0 else { throw Failure.noEvidence }
        guard report.includedLines <= report.matchingLines,
              report.text.utf8.count <= LocalWorkspaceStore.maximumTextBytes else { throw Failure.invalidResult }
        // The query alone does not determine the sensitivity of the result.
        // Reclassify actual output locally and stop if owner approval is needed.
        let classification = DataClassification.effectiveClassification(
            baseClassification: .init(level: .contextualPrivateData, reason: "Local evidence"),
            detectorResult: SensitiveDataDetector().detect(in: report.text))
        let release = PolicyEngine().decide(.init(privacyMode: .localOnly,
            dataClassification: classification, actionRisk: .read, requestedDelegationTarget: .localDevice))
        audit.record(.init(type: release.isAllowed && !release.requiresApproval ? .policyDecision : .blocked,
            message: "Local evidence release policy checked.", dataSensitivity: classification.level))
        guard release.isAllowed, !release.requiresApproval else { throw Failure.policyDenied }
        try Task.checkCancellation()
        try progress(.validate)
        return .init(report: report.text, matchingLines: report.matchingLines,
            includedLines: report.includedLines, completed: plan, audit: audit.metadataSnapshot(), attemptedModes: attemptedModes)
    }
}
