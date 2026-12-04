import Foundation
import AgentCore

/// Deterministic report assembly after a completed local plan. Keeps the
/// original citations and per-search omission counts; never truncates silently.
enum LocalEvidenceReport {
    enum Failure: Error, Equatable { case invalidResults, tooLarge, policyDenied, existingNote }

    static func assemble(_ results: [LocalEvidenceTask.Result]) throws -> String {
        try Task.checkCancellation()
        guard (1...3).contains(results.count), results.allSatisfy({
            $0.completed == LocalEvidenceTask.plan && $0.includedLines > 0 &&
            $0.includedLines <= $0.matchingLines
        }) else { throw Failure.invalidResults }
        let sections = results.enumerated().map { "Suchauftrag \($0.offset + 1)\n\($0.element.report)" }
        let text = "Lokaler Arbeitsbericht (Quellen-Momentaufnahmen, keine KI-Zusammenfassung)\n\n" + sections.joined(separator: "\n\n")
        guard text.utf8.count <= LocalWorkspaceStore.maximumTextBytes else { throw Failure.tooLarge }
        try requireRelease(text)
        return text
    }

    static func preview(_ results: [LocalEvidenceTask.Result], name: String,
                        store: LocalWorkspaceStore) throws -> LocalWorkspacePreview {
        let text = try assemble(results)
        let preview = try store.preview(name: name, text: text)
        guard preview.previous == nil else { throw Failure.existingNote }
        return preview
    }

    static func save(_ preview: LocalWorkspacePreview, store: LocalWorkspaceStore,
                     confirmedByOwner: Bool) throws {
        guard confirmedByOwner else { throw LocalWorkspaceError.confirmationRequired }
        guard preview.previous == nil else { throw Failure.existingNote }
        try Task.checkCancellation()
        try requireRelease(preview.proposed)
        try store.apply(preview, confirmedByOwner: confirmedByOwner)
    }

    private static func requireRelease(_ text: String) throws {
        let classification = DataClassification.effectiveClassification(
            baseClassification: .init(level: .contextualPrivateData, reason: "Local plan report"),
            detectorResult: SensitiveDataDetector().detect(in: text))
        let decision = PolicyEngine().decide(.init(privacyMode: .localOnly,
            dataClassification: classification, actionRisk: .prepare, requestedDelegationTarget: .localDevice))
        guard decision.isAllowed, !decision.requiresApproval else { throw Failure.policyDenied }
    }
}
