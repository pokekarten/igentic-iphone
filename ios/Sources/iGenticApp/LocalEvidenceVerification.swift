import Foundation
import AgentCore

/// Read-only check of cited source bytes. A match is not semantic verification.
public enum LocalEvidenceVerification {
    public struct Result: Equatable, Sendable {
        public let checked: Int
        public let unchanged: Int
        public var changedOrMissing: Int { checked - unchanged }
    }

    public enum Failure: Error, Equatable { case invalidSavedReport, missingReport, policyDenied }

    static func verify(_ results: [LocalEvidenceTask.Result], workspace: URL) throws -> Result {
        guard (1...3).contains(results.count), results.allSatisfy({
            $0.completed == LocalEvidenceTask.plan &&
            (1...LocalWorkspaceSearch.maximumReportLines).contains($0.includedLines) &&
            $0.includedLines == $0.sourceReport.sources.count &&
            $0.includedLines <= $0.matchingLines
        }) else { throw LocalEvidenceReport.Failure.invalidResults }
        let sources = results.flatMap { $0.sourceReport.sources }
        return try execute(workspace: workspace, input: "Verify local source citations") { _ in sources }
    }

    /// The owner selects an ordinary saved report by name. Its citations are
    /// untrusted claims, not authenticated provenance or permission to write.
    public static func verifySaved(name: String, workspace: URL) throws -> Result {
        try execute(workspace: workspace, input: name) { store in
            guard let text = try store.read(name: name) else { throw Failure.missingReport }
            let classification = DataClassification.effectiveClassification(
                baseClassification: .init(level: .contextualPrivateData, reason: "Saved local report"),
                detectorResult: SensitiveDataDetector().detect(in: text))
            let decision = PolicyEngine().decide(.init(privacyMode: .localOnly,
                dataClassification: classification, actionRisk: .read, requestedDelegationTarget: .localDevice))
            guard decision.isAllowed, !decision.requiresApproval else { throw Failure.policyDenied }
            return try parseSaved(text, reportName: name)
        }
    }

    private static func execute(workspace: URL, input: String,
                                load: @escaping (LocalWorkspaceStore) throws -> [LocalWorkspaceSearch.SourceLine]) throws -> Result {
        let audit = AuditLog()
        let executor = try LocalReadToolExecutor<Result>(bindings: [
            .init(intent: .findFile, definition: .init(name: "findFile", requiredDataLevel: .contextualPrivateData,
                actionRisk: .read, description: "Verify local source citations"), invoke: { _ in
                let store = LocalWorkspaceStore(directory: workspace, createDirectoryIfMissing: false)
                let sources = try load(store)
                var unchanged = 0
                for name in Set(sources.map(\.name)).sorted() {
                    try Task.checkCancellation()
                    guard let text = try store.read(name: name) else { continue }
                    // A previously permitted citation does not authorize a newly
                    // restricted source note. Apply the same full-source policy
                    // as evidence retrieval before comparing any source bytes.
                    let detection = SensitiveDataDetector().detect(in: text)
                    let classification = DataClassification.effectiveClassification(
                        baseClassification: .init(level: .contextualPrivateData, reason: "Local source note"),
                        detectorResult: detection)
                    let decision = PolicyEngine().decide(.init(privacyMode: .localOnly,
                        dataClassification: classification, actionRisk: .read, requestedDelegationTarget: .localDevice,
                        sensitiveDataFindings: detection.findings))
                    audit.record(.init(type: decision.isAllowed && !decision.requiresApproval ? .policyDecision : .blocked,
                        message: "Local citation source policy checked.", dataSensitivity: classification.level))
                    guard decision.isAllowed, !decision.requiresApproval else { throw Failure.policyDenied }
                    let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                    for source in sources where source.name == name {
                        if source.number > 0, source.number <= lines.count,
                           lines[source.number - 1].utf8.elementsEqual(source.text.utf8) { unchanged += 1 }
                    }
                }
                return Result(checked: sources.count, unchanged: unchanged)
            }, releaseText: { "Checked \($0.checked); unchanged \($0.unchanged)" })
        ])
        return try executor.execute(.init(userText: input, intent: .findFile,
            dataClassification: .init(level: .contextualPrivateData, reason: "Local report verification"),
            actionRisk: .read, requestedDelegationTarget: .localDevice), audit: audit)
    }
    /// Parse only the exact report format produced by LocalEvidenceReport.
    /// Reject malformed records in full before reading any cited note.
    private static func parseSaved(_ text: String, reportName: String) throws -> [LocalWorkspaceSearch.SourceLine] {
        let blocks = text.components(separatedBy: "\n\n")
        guard (2...4).contains(blocks.count),
              blocks[0] == "Lokaler Arbeitsbericht (Quellen-Momentaufnahmen, keine KI-Zusammenfassung)"
        else { throw Failure.invalidSavedReport }
        func number(_ s: Substring, maximum: Int) -> Int? {
            guard !s.isEmpty, s.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(s), (0...maximum).contains(value), String(value) == s else { return nil }
            return value
        }
        var sources: [LocalWorkspaceSearch.SourceLine] = []
        for (index, block) in blocks.dropFirst().enumerated() {
            try Task.checkCancellation()
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false)
            guard (6...13).contains(lines.count), lines[0] == "Suchauftrag \(index + 1)",
                  lines[1] == "Lokaler Belegauszug (Momentaufnahme, keine KI-Zusammenfassung)",
                  lines[2].hasPrefix("Suchtext: ") else { throw Failure.invalidSavedReport }
            let suffix = lines[2].hasSuffix(" (Phrase)") ? " (Phrase)" : " (alle Wörter)"
            guard lines[2].hasSuffix(suffix) else { throw Failure.invalidSavedReport }
            let query = String(lines[2].dropFirst("Suchtext: ".count).dropLast(suffix.count))
            _ = try LocalWorkspaceSearch.validateQuery(query, mode: suffix == " (Phrase)" ? .literal : .allTerms)
            // Reconstruct the fixed count header exactly.
            let fields = lines[3].split(separator: " ")
            guard fields.count == 8, fields[0] == "Treffer:", fields[2] == "Notizen,",
                  fields[4] == "passende", fields[5] == "Zeilen;", fields[7] == "enthalten.",
                  let notes = number(fields[1], maximum: LocalWorkspaceSearch.maximumNotes), notes > 0,
                  let matched = number(fields[3], maximum: LocalWorkspaceSearch.maximumNotes * LocalWorkspaceStore.maximumTextBytes),
                  let included = number(fields[6], maximum: LocalWorkspaceSearch.maximumReportLines), included > 0,
                  included == lines.count - 5, matched >= included, matched >= notes,
                  lines[3] == "Treffer: \(notes) Notizen, \(matched) passende Zeilen; \(included) enthalten.",
                  lines[4] == "Ausgelassen (Zeilen-/Größenlimit): \(matched - included)."
            else { throw Failure.invalidSavedReport }
            var seen = Set<String>()
            for line in lines.dropFirst(5) {
                guard line.first == "[", let end = line.firstIndex(of: "]"),
                      line[line.index(after: end)...].hasPrefix(" ") else { throw Failure.invalidSavedReport }
                let address = line[line.index(after: line.startIndex)..<end].split(separator: ":", omittingEmptySubsequences: false)
                guard address.count == 2, (1...32).contains(address[0].utf8.count),
                      address[0].utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45 }),
                      String(address[0]) != reportName,
                      let position = number(address[1], maximum: LocalWorkspaceStore.maximumTextBytes), position > 0,
                      seen.insert(String(line[...end])).inserted else { throw Failure.invalidSavedReport }
                let excerpt = String(line[line.index(after: end)...].dropFirst())
                guard !excerpt.isEmpty, excerpt.utf8.count <= LocalWorkspaceSearch.maximumReportLineBytes,
                      !excerpt.contains(where: \.isNewline) else { throw Failure.invalidSavedReport }
                sources.append(.init(name: String(address[0]), number: position, text: excerpt))
            }
        }
        return sources
    }
}
