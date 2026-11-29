import Foundation
import AgentCore

/// Explicit read-only check of live typed citations. Does not parse saved
/// reports or return newly read text. A match is not semantic verification.
enum LocalEvidenceVerification {
    struct Result: Equatable, Sendable {
        let checked: Int
        let unchanged: Int
        var changedOrMissing: Int { checked - unchanged }
    }

    static func verify(_ results: [LocalEvidenceTask.Result], workspace: URL) throws -> Result {
        guard (1...3).contains(results.count), results.allSatisfy({
            $0.completed == LocalEvidenceTask.plan &&
            (1...LocalWorkspaceSearch.maximumReportLines).contains($0.includedLines) &&
            $0.includedLines == $0.sourceReport.sources.count &&
            $0.includedLines <= $0.matchingLines
        }) else { throw LocalEvidenceReport.Failure.invalidResults }
        let sources = results.flatMap { $0.sourceReport.sources }
        let executor = try LocalReadToolExecutor<Result>(bindings: [
            .init(intent: .findFile, definition: .init(name: "findFile", requiredDataLevel: .contextualPrivateData,
                actionRisk: .read, description: "Verify local source citations"), invoke: { _ in
                let store = LocalWorkspaceStore(directory: workspace, createDirectoryIfMissing: false)
                var unchanged = 0
                for name in Set(sources.map(\.name)).sorted() {
                    try Task.checkCancellation()
                    guard let text = try store.read(name: name) else { continue }
                    let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                    for source in sources where source.name == name {
                        if source.number > 0, source.number <= lines.count,
                           lines[source.number - 1].utf8.elementsEqual(source.text.utf8) { unchanged += 1 }
                    }
                }
                return Result(checked: sources.count, unchanged: unchanged)
            }, releaseText: { "Checked \($0.checked); unchanged \($0.unchanged)" })
        ])
        return try executor.execute(.init(userText: "Verify local source citations", intent: .findFile,
            dataClassification: .init(level: .contextualPrivateData, reason: "Local report verification"),
            actionRisk: .read, requestedDelegationTarget: .localDevice), audit: AuditLog())
    }
}
