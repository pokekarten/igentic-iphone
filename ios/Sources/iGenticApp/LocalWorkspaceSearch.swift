import Foundation

/// Explicit, first-party local search. No model, remote tool, file paths or
/// automatic indexing. The UI supplies the existing workspace store only.
enum LocalWorkspaceSearch {
    enum Failure: Error, Equatable { case invalidQuery, invalidScope, unavailableNote }
    struct Hit: Equatable, Sendable {
        let name: String
        let matchingLines: Int
    }

    static let maximumNotes = 64
    static let maximumQueryBytes = 128
    static let maximumNoteBytes = 8192

    /// The production path uses only app-owned, bounded workspace reads.
    static func search(query: String, store: LocalWorkspaceStore) throws -> [Hit] {
        try search(query: query, list: { try store.searchNames() },
                   read: { try store.read(name: $0) })
    }

    static func search(query: String, list: () throws -> [String],
                       read: (String) throws -> String?) throws -> [Hit] {
        guard query.utf8.count <= maximumQueryBytes,
              query.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw Failure.invalidQuery
        }
        let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { throw Failure.invalidQuery }
        let names = try list()
        guard names.count <= maximumNotes, Set(names).count == names.count,
              names.allSatisfy(validName) else { throw Failure.invalidScope }
        let locale = Locale(identifier: "en_US_POSIX")
        var hits: [Hit] = []
        for name in names.sorted() {
            guard let text = try read(name), text.utf8.count <= maximumNoteBytes else {
                throw Failure.unavailableNote
            }
            let count = text.split(whereSeparator: \.isNewline).reduce(0) { total, line in
                total + (String(line).range(of: phrase, options: [.caseInsensitive], locale: locale) == nil ? 0 : 1)
            }
            if count > 0 { hits.append(.init(name: name, matchingLines: count)) }
        }
        return hits
    }

    private static func validName(_ name: String) -> Bool {
        (1...32).contains(name.utf8.count) && name.utf8.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) ||
            (48...57).contains(byte) || byte == 95 || byte == 45
        }
    }
}
