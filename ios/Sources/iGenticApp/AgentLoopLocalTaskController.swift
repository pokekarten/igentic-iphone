import Foundation
import AgentCore

/// First composition slice for explicitly owner-selected, in-process local reads.
/// Not a model-callable tool, durable queue, permission grant, or remote executor.
@MainActor
final class AgentLoopLocalTaskController {
    enum Stage: String, Codable, Equatable, Sendable {
        case diagnostics, document
    }

    struct Result: Sendable, Equatable {
        enum Outcome: Equatable, Sendable {
            case completed, diagnosticsFailed, documentFailed, cancelled, expired, alreadyStarted, journalFailed, modelUnavailable
        }
        let outcome: Outcome
        let completed: [Stage]
        // Local UI only; never export through a Shortcut, receipt or model prompt.
        let localDiagnostics: String?
        let localExcerpts: [String]
        // Assigned only after the journal publishes a terminal checkpoint.
        var attemptID: UUID? = nil
    }

    private var started = false

    /// The caller must independently obtain owner selection of the document and
    /// diagnostic goal. Adapters are trusted native/in-process code, not model
    /// instructions. Both existing workflows retain their own policy checks.
    func run(
        goal: AgentLoopDiagnosticGoal,
        readStatus: @MainActor () -> AgentLoopLocalStatus,
        checkModel: @MainActor () -> Bool,
        inspectCapabilities: @MainActor () -> Int = { AgentHomeCapabilityCatalog.navigationTools().count },
        recognize: @MainActor () async throws -> [String],
        select: @MainActor ([String]) async throws -> [Int],
        elapsed: @MainActor () -> TimeInterval,
        checkpoint: @MainActor (Stage) throws -> Void = { _ in }
    ) async -> Result {
        var completed: [Stage] = []
        func stopped(_ outcome: Result.Outcome) -> Result {
            .init(outcome: outcome, completed: completed, localDiagnostics: nil, localExcerpts: [])
        }
        guard !started else { return stopped(.alreadyStarted) }
        // Set before any callback/await; a reentrant or repeated call cannot
        // execute another task on this controller, even after failure.
        started = true
        var previous: TimeInterval = 0
        var expired = false
        func boundedElapsed() -> TimeInterval {
            if expired { return .infinity }
            let age = elapsed()
            guard age.isFinite, age >= previous, age < 60 else {
                expired = true
                return .infinity
            }
            previous = age
            return age
        }
        func failure() -> Result.Outcome? {
            if Task.isCancelled { return .cancelled }
            return boundedElapsed().isFinite ? nil : .expired
        }
        if let stop = failure() { return stopped(stop) }
        let diagnostic = await AgentLoopLocalDiagnosticWorkflow.runDeterministic(
            goal: goal, readStatus: readStatus, checkModel: checkModel,
            inspectCapabilities: inspectCapabilities, elapsed: boundedElapsed)
        if let stop = failure() { return stopped(stop) }
        guard diagnostic.outcome == .completed, let report = diagnostic.localReport else {
            return stopped(.diagnosticsFailed)
        }
        do { try checkpoint(.diagnostics) } catch { return stopped(.journalFailed) }
        completed.append(.diagnostics)
        let document = await AgentLoopDocumentWorkflow.run(
            recognize: recognize, select: select, elapsed: boundedElapsed)
        if let stop = failure() { return stopped(stop) }
        guard document.outcome == .completed else { return stopped(.documentFailed) }
        do { try checkpoint(.document) } catch { return stopped(.journalFailed) }
        completed.append(.document)
        // Check the deadline again after the synchronous checkpoint write.
        // Preserve recorded stages, but never publish stale private results.
        if let stop = failure() { return stopped(stop) }
        return .init(outcome: .completed, completed: completed,
                     localDiagnostics: report, localExcerpts: document.excerpts)
    }

    /// One useful end-to-end local task, using only deterministic selection.
    /// Reject invalid keywords before reading status, OCR or creating a task.
    static func runKeywordTask(
        journal: AgentLoopLocalTaskJournal, keywords: [String],
        readStatus: @MainActor () -> AgentLoopLocalStatus,
        checkModel: @MainActor () -> Bool,
        recognize: @MainActor () async throws -> [String],
        elapsed: @MainActor () -> TimeInterval
    ) async throws -> Result {
        guard AgentLoopDocumentWorkflow.validKeywords(keywords) else {
            return .init(outcome: .documentFailed, completed: [], localDiagnostics: nil, localExcerpts: [])
        }
        return try await journal.run { checkpoint in
            await AgentLoopLocalTaskController().run(goal: .extended, readStatus: readStatus,
                checkModel: checkModel, recognize: recognize, select: { lines in
                    AgentLoopDocumentWorkflow.selectLiteralKeywords(keywords, lines: lines)
                }, elapsed: elapsed, checkpoint: checkpoint)
        }
    }

    /// A trusted in-process adapter bound to one exact admitted model. The
    /// adapter must verify the model at load, enforce resource limits during
    /// inference and return source indices only. No external provider path.
    struct DocumentProvider {
        let candidate: OfflineModelRouter.Candidate
        let select: @MainActor (String, [String]) async throws -> [Int]
    }

    /// Model-assisted source extraction uses the same native controller,
    /// policy, deadline and journal as the model-free keyword workflow.
    /// Select once before reading; recheck only the selected provider before
    /// inference. Never replay a task or silently change its meaning.
    static func runModelTask(
        journal: AgentLoopLocalTaskJournal, focus: String, providers: [DocumentProvider],
        mode: OfflineModelRouter.Mode = .onDeviceAutomatic,
        minimumContextBudgetClass: LocalModelContextBudgetClass = .compact,
        budget: @MainActor () -> DeviceModelBudget,
        readStatus: @MainActor () -> AgentLoopLocalStatus,
        checkModel: @MainActor () -> Bool,
        recognize: @MainActor () async throws -> [String],
        elapsed: @MainActor () -> TimeInterval
    ) async throws -> Result {
        func rejected(_ outcome: Result.Outcome) -> Result {
            .init(outcome: outcome, completed: [], localDiagnostics: nil, localExcerpts: [])
        }
        guard AgentLoopDocumentWorkflow.allowedFocus(focus) else { return rejected(.documentFailed) }
        try Task.checkCancellation()
        guard case let .model(model) = OfflineModelRouter.select(role: .documentSelection,
            sensitivity: .contextualPrivateData, candidates: providers.map(\.candidate), budget: budget(),
            mode: mode, minimumContextBudgetClass: minimumContextBudgetClass),
              let provider = providers.first(where: { $0.candidate.model == model })
        else { return rejected(.modelUnavailable) }
        return try await journal.run { checkpoint in
            await AgentLoopLocalTaskController().run(goal: .extended, readStatus: readStatus,
                checkModel: checkModel, recognize: recognize, select: { lines in
                    try Task.checkCancellation()
                    guard OfflineModelRouter.select(role: .documentSelection, sensitivity: .contextualPrivateData,
                        candidates: [provider.candidate], budget: budget(), mode: mode,
                        minimumContextBudgetClass: minimumContextBudgetClass) == .model(model) else { return [] }
                    return try await provider.select(focus, lines)
                }, elapsed: elapsed, checkpoint: checkpoint)
        }
    }

}
