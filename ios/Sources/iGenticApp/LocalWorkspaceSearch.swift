import Foundation

/// Explicit, first-party local search. No model, remote tool, file paths or
/// automatic indexing. The UI supplies the existing workspace store only.
enum LocalWorkspaceSearch {
    enum Failure: Error, Equatable { case invalidQuery, invalidScope, unavailableNote }
    enum Mode: String, CaseIterable, Sendable { case literal, allTerms }
    struct Hit: Equatable, Sendable {
        let name: String
        let matchingLines: Int
    }

    struct SourceLine: Equatable, Sendable {
        let name: String
        let number: Int
        let text: String
        var citedText: String { "[\(name):\(number)] \(text)" }
    }

    struct Report: Equatable, Sendable {
        let text: String
        let sources: [SourceLine]
        var includedLines: Int { sources.count }
        let matchingLines: Int
    }

    static let maximumNotes = 64
    static let maximumQueryBytes = 128
    static let maximumNoteBytes = 8192
    static let maximumTerms = 8
    static let maximumReportLines = 8
    static let maximumReportLineBytes = 512

    /// The production path uses only app-owned, bounded workspace reads.
    static func search(query: String, mode: Mode = .literal, store: LocalWorkspaceStore) throws -> [Hit] {
        try search(query: query, mode: mode, list: { try store.searchNames() },
                   read: { try store.read(name: $0) })
    }

    static func search(query: String, mode: Mode = .literal, list: () throws -> [String],
                       read: (String) throws -> String?) throws -> [Hit] {
        try scan(query: query, mode: mode, list: list, read: read, collect: nil)
    }

    /// Explicit owner-requested evidence snapshot. Whole matching source lines,
    /// with names and original line numbers; no model, write, or network.
    static func report(query: String, mode: Mode = .literal, store: LocalWorkspaceStore,
                       authorizeMatchedNote: (String) throws -> Void = { _ in }) throws -> Report {
        try report(query: query, mode: mode, list: { try store.searchNames() },
                   read: { try store.read(name: $0) }, authorizeMatchedNote: authorizeMatchedNote)
    }

    static func report(query: String, mode: Mode = .literal, list: () throws -> [String],
                       read: (String) throws -> String?,
                       authorizeMatchedNote: (String) throws -> Void = { _ in }) throws -> Report {
        var excerpts: [SourceLine] = []
        let hits = try scan(query: query, mode: mode, list: list, read: read, authorizeMatchedNote: authorizeMatchedNote) { name, number, line in
            guard excerpts.count < maximumReportLines, line.utf8.count <= maximumReportLineBytes else { return }
            excerpts.append(.init(name: name, number: number, text: line))
        }
        let matched = hits.reduce(0) { $0 + $1.matchingLines }
        let header = "Lokaler Belegauszug (Momentaufnahme, keine KI-Zusammenfassung)\nSuchtext: \(query.trimmingCharacters(in: .whitespacesAndNewlines)) (\(mode == .literal ? "Phrase" : "alle Wörter"))\nTreffer: \(hits.count) Notizen, \(matched) passende Zeilen; \(excerpts.count) enthalten.\nAusgelassen (Zeilen-/Größenlimit): \(matched - excerpts.count).\n"
        return .init(text: header + excerpts.map(\.citedText).joined(separator: "\n"),
                     sources: excerpts, matchingLines: matched)
    }

    private static func scan(query: String, mode: Mode, list: () throws -> [String],
                             read: (String) throws -> String?,
                             authorizeMatchedNote: (String) throws -> Void = { _ in },
                             collect: ((String, Int, String) -> Void)?) throws -> [Hit] {
        let (phrase, terms) = try validateQuery(query, mode: mode)
        let names = try list()
        guard names.count <= maximumNotes, Set(names).count == names.count,
              names.allSatisfy(validName) else { throw Failure.invalidScope }
        let locale = Locale(identifier: "en_US_POSIX")
        var hits: [Hit] = []
        for name in names.sorted() {
            guard let text = try read(name), text.utf8.count <= maximumNoteBytes else {
                throw Failure.unavailableNote
            }
            // Keep blank lines for source numbering, but never count them as matches.
            let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            var found = Set<String>()
            var matchedIndices: [Int] = []
            for (index, line) in lines.enumerated() {
                if mode == .literal {
                    if String(line).range(of: phrase, options: [.caseInsensitive], locale: locale) != nil {
                        matchedIndices.append(index)
                    }
                } else {
                    let matched = tokens(String(line)).intersection(terms)
                    if !matched.isEmpty { matchedIndices.append(index); found.formUnion(matched) }
                }
            }
            guard !matchedIndices.isEmpty, mode == .literal || found == terms else { continue }
            // Authorize the complete matching note before any counts or excerpts contribute.
            try authorizeMatchedNote(text)
            hits.append(.init(name: name, matchingLines: matchedIndices.count))
            if let collect {
                for index in matchedIndices { collect(name, index + 1, String(lines[index])) }
            }
        }
        return mode == .literal ? hits : hits.sorted {
            $0.matchingLines == $1.matchingLines ? $0.name < $1.name : $0.matchingLines > $1.matchingLines
        }
    }

    static func validateQuery(_ query: String, mode: Mode) throws -> (String, Set<String>) {
        guard query.utf8.count <= maximumQueryBytes,
              query.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw Failure.invalidQuery
        }
        let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { throw Failure.invalidQuery }
        let terms = mode == .allTerms ? tokens(phrase) : []
        if mode == .allTerms && (terms.isEmpty || terms.count > maximumTerms) {
            throw Failure.invalidQuery
        }
        return (phrase, terms)
    }

    private static func tokens(_ text: String) -> Set<String> {
        let folded = text.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive],
                                                                        locale: Locale(identifier: "en_US_POSIX"))
        return Set(folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
    }

    private static func validName(_ name: String) -> Bool {
        (1...32).contains(name.utf8.count) && name.utf8.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) ||
            (48...57).contains(byte) || byte == 95 || byte == 45
        }
    }
}
