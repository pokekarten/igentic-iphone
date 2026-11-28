import Foundation

/// Owner-only bridge from a completed native document task to the existing
/// protected workspace. Never include diagnostic observations or task metadata
/// in note content. No model, network, automatic write or remote entry point.
@MainActor
struct LocalWorkspaceSourceDraft {
    enum Failure: Error, Equatable { case invalidResult, staleAttempt }
    let attemptID: UUID
    let preview: LocalWorkspacePreview

    private init(attemptID: UUID, preview: LocalWorkspacePreview) {
        self.attemptID = attemptID
        self.preview = preview
    }

    static func prepare(result: AgentLoopLocalTaskController.Result, name: String,
                        journal: AgentLoopLocalTaskJournal, store: LocalWorkspaceStore) throws -> Self {
        guard result.outcome == .completed, let id = result.attemptID,
              result.completed == [.diagnostics, .document],
              (1...3).contains(result.localExcerpts.count),
              result.localExcerpts.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  && $0.utf8.count <= 512
                  && !$0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) }) else {
            throw Failure.invalidResult
        }
        try requireCompleted(id: id, journal: journal)
        // Exact OCR source lines only, not the private device report.
        let preview = try store.preview(name: name, text: result.localExcerpts.joined(separator: "\n"))
        return .init(attemptID: id, preview: preview)
    }

    func save(journal: AgentLoopLocalTaskJournal, store: LocalWorkspaceStore,
              confirmedByOwner: Bool) throws {
        guard confirmedByOwner else { throw LocalWorkspaceError.confirmationRequired }
        try Self.requireCompleted(id: attemptID, journal: journal)
        // The existing store independently rejects a stale note preview and
        // publishes a protected file atomically. This is a foreground UI
        // safeguard, not a multi-store transaction or a write receipt.
        try store.apply(preview, confirmedByOwner: confirmedByOwner)
    }

    private static func requireCompleted(id: UUID, journal: AgentLoopLocalTaskJournal) throws {
        guard let record = try journal.snapshot(), record.id == id,
              record.status == .completed, record.stages == [.diagnostics, .document] else {
            throw Failure.staleAttempt
        }
    }
}
