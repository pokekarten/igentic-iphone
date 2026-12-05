import Foundation
import AgentCore

/// A bounded local agent: retrieve evidence, request typed source indices,
/// validate the result, and return a draft. No autonomous write or tool grant.
@MainActor
enum LocalWorkspaceAgent {
    struct Result: Equatable, Sendable {
        let outcome: AgentLoopDocumentResult.Outcome
        let report: LocalWorkspaceSearch.Report?
    }

    static func refine(
        report: LocalWorkspaceSearch.Report, focus: String,
        available: @MainActor () -> Bool,
        select: @MainActor (String, [String]) async throws -> [Int],
        elapsed: @MainActor () -> TimeInterval
    ) async -> Result {
        func stopped(_ outcome: AgentLoopDocumentResult.Outcome) -> Result {
            .init(outcome: outcome, report: nil)
        }
        guard !Task.isCancelled else { return stopped(.cancelled) }
        guard AgentLoopDocumentWorkflow.allowedFocus(focus),
              (1...LocalWorkspaceSearch.maximumReportLines).contains(report.sources.count) else {
            return stopped(.inputRejected)
        }
        guard available() else { return stopped(.modelUnavailable) }
        var chosen: [Int] = []
        let decision = await AgentLoopDocumentWorkflow.run(
            recognize: { report.sources.map(\.text) },
            select: { lines in
                // No retry or fallback; recheck the selected local provider.
                guard available() else { return [] }
                chosen = try await select(focus, lines)
                return chosen
            }, elapsed: elapsed)
        guard decision.outcome == .completed else { return stopped(decision.outcome) }
        guard !Task.isCancelled else { return stopped(.cancelled) }
        let sources = chosen.sorted().map { report.sources[$0 - 1] }
        let header = "Lokale KI-Quellenauswahl (keine verifizierte Antwort)\nFrage: \(focus)\nAuswahl: \(sources.count) von \(report.sources.count) vorgefilterten Zeilen; insgesamt \(report.matchingLines) Suchtreffer.\n"
        return .init(outcome: .completed, report: .init(
            text: header + sources.map(\.citedText).joined(separator: "\n"),
            sources: sources, matchingLines: report.matchingLines))
    }

    /// One owner-started task through the same policy-checked retrieval as CLI.
    static func runTask(query: String, focus: String, workspace: URL,
                        available: @MainActor () -> Bool,
                        select: @MainActor (String, [String]) async throws -> [Int],
                        elapsed: @MainActor () -> TimeInterval) async -> Result {
        guard !Task.isCancelled else { return .init(outcome: .cancelled, report: nil) }
        guard AgentLoopDocumentWorkflow.allowedFocus(focus) else {
            return .init(outcome: .inputRejected, report: nil)
        }
        let age = elapsed()
        guard age.isFinite, age >= 0, age < 60 else { return .init(outcome: .expired, report: nil) }
        guard available() else { return .init(outcome: .modelUnavailable, report: nil) }
        let evidence: LocalEvidenceTask.Result
        do { evidence = try LocalEvidenceTask.run(query: query, mode: .adaptive, workspace: workspace) }
        catch is CancellationError { return .init(outcome: .cancelled, report: nil) }
        catch LocalEvidenceTask.Failure.policyDenied { return .init(outcome: .inputRejected, report: nil) }
        catch LocalEvidenceTask.Failure.noEvidence { return .init(outcome: .selectionRejected, report: nil) }
        catch { return .init(outcome: .failed, report: nil) }
        let afterSearch = elapsed()
        guard afterSearch.isFinite, afterSearch >= age, afterSearch < 60 else {
            return .init(outcome: .expired, report: nil)
        }
        return await refine(report: evidence.sourceReport, focus: focus, available: available,
                            select: select, elapsed: elapsed)
    }

    #if os(iOS) && canImport(Vision) && canImport(FoundationModels)
    static func runTaskOnDevice(query: String, focus: String, workspace: URL) async -> Result {
        let start = ContinuousClock.now
        let runtime = AppleFoundationModelsRuntime()
        return await runTask(query: query, focus: focus, workspace: workspace, available: {
            runtime.assess(.init(capability: .structuredProposal, dataSensitivity: .contextualPrivateData,
                                 allowedExecutionKinds: [.system])).isAccepted
        }, select: { focus, lines in
            try await AgentLoopDocumentWorkflow.selectOnDevice(focus: focus, lines: lines)
        }, elapsed: {
            let d = start.duration(to: .now).components
            return Double(d.seconds) + Double(d.attoseconds) / 1e18
        })
    }

    static func refineOnDevice(report: LocalWorkspaceSearch.Report, focus: String) async -> Result {
        let start = ContinuousClock.now
        let runtime = AppleFoundationModelsRuntime()
        return await refine(report: report, focus: focus, available: {
            runtime.assess(.init(capability: .structuredProposal, dataSensitivity: .contextualPrivateData,
                                 allowedExecutionKinds: [.system])).isAccepted
        }, select: { focus, lines in
            try await AgentLoopDocumentWorkflow.selectOnDevice(focus: focus, lines: lines)
        }, elapsed: {
            let d = start.duration(to: .now).components
            return Double(d.seconds) + Double(d.attoseconds) / 1e18
        })
    }
    #endif
}
