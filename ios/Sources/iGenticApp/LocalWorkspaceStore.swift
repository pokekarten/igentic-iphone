import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A first-party text-only workspace inside the app sandbox.
/// Models, MCP clients and remote transports are deliberately not given this store.
public struct LocalWorkspacePreview: Equatable, Sendable {
    public let name: String
    public let previous: String?
    public let proposed: String

    public var willReplaceExistingNote: Bool { previous != nil }
}

public enum LocalWorkspaceError: Error, Equatable {
    case invalidName
    case invalidText
    case unsafeEntry
    case stalePreview
    case confirmationRequired
    case workspaceCapacityExceeded
}

extension LocalWorkspaceError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidName: "Nur 1–32 Buchstaben, Ziffern, _ oder - als Notizname."
        case .invalidText: "Maximal 8192 UTF-8-Bytes ohne Steuerzeichen."
        case .unsafeEntry: "Unsicherer oder nicht lesbarer Eintrag. Keine Änderung."
        case .stalePreview: "Notiz wurde seit der Vorschau verändert. Bitte erneut prüfen."
        case .confirmationRequired: "Zum Speichern ist eine ausdrückliche Bestätigung nötig."
        case .workspaceCapacityExceeded: "Der lokale Arbeitsbereich ist voll. Vorhandene Notizen bleiben erhalten."
        }
    }
}

public struct LocalWorkspaceStore {
    public static let maximumTextBytes = 8192
    private static let maximumDirectoryEntries = 128
    private let directory: URL
    private let createDirectoryIfMissing: Bool
    private let fileManager = FileManager.default

    public init(directory: URL = LocalWorkspaceStore.defaultDirectory()) {
        self.init(directory: directory, createDirectoryIfMissing: true)
    }

    init(directory: URL, createDirectoryIfMissing: Bool) {
        self.directory = directory
        self.createDirectoryIfMissing = createDirectoryIfMissing
    }

    public static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iGentic/LocalWorkspace", isDirectory: true)
    }

    public func listNames() throws -> [String] {
        try ensureDirectory()
        let entries = try fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]
        )
        return try entries.compactMap { url in
            guard url.pathExtension == "txt" else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            try validateName(name)
            try requireRegularFile(url)
            return name
        }.sorted()
    }

    /// Bounded enumeration for search. Count every immediate entry (including
    /// ignored files and staging directories); never descend into subdirectories.
    /// Existing listNames semantics are unchanged for other callers.
    func searchNames() throws -> [String] {
        try scanForSearch().names
    }

    private func scanForSearch() throws -> (names: [String], visited: Int) {
        try ensureDirectory()
        var failed = false
        guard let entries = fileManager.enumerator(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsSubdirectoryDescendants], errorHandler: { _, _ in
                failed = true
                return false
            }) else { throw LocalWorkspaceError.unsafeEntry }
        var visited = 0
        var names: [String] = []
        for case let url as URL in entries {
            visited += 1
            guard visited <= Self.maximumDirectoryEntries else { throw LocalWorkspaceSearch.Failure.invalidScope }
            guard url.pathExtension == "txt" else { continue }
            guard names.count < LocalWorkspaceSearch.maximumNotes else {
                throw LocalWorkspaceSearch.Failure.invalidScope
            }
            let name = url.deletingPathExtension().lastPathComponent
            try validateName(name)
            try requireRegularFile(url)
            names.append(name)
        }
        guard !failed else { throw LocalWorkspaceError.unsafeEntry }
        return (names.sorted(), visited)
    }

    public func read(name: String) throws -> String? {
        try validateName(name)
        try ensureDirectory()
        let url = fileURL(name)
        // Validate and read the same opened inode. Nonblocking open prevents
        // a FIFO from hanging, and O_NOFOLLOW rejects even dangling symlinks.
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw LocalWorkspaceError.unsafeEntry
        }
        defer { _ = close(fd) }
        var before = stat()
        guard fstat(fd, &before) == 0,
              before.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              before.st_nlink == 1,
              (0...Int64(Self.maximumTextBytes)).contains(Int64(before.st_size))
        else { throw LocalWorkspaceError.unsafeEntry }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let bytes: Data
        do { bytes = try handle.read(upToCount: Self.maximumTextBytes + 1) ?? Data() }
        catch { throw LocalWorkspaceError.unsafeEntry }
        var after = stat()
        guard fstat(fd, &after) == 0, after.st_nlink == 1,
              before.st_size == after.st_size, bytes.count == Int(before.st_size),
              bytes.count <= Self.maximumTextBytes
        else { throw LocalWorkspaceError.unsafeEntry }
        // String(decoding:as:) is available on macOS 14 and preserves a
        // leading BOM. Reject any repair of malformed UTF-8 by requiring
        // an exact round trip, including legitimate U+FFFD characters.
        let content = String(decoding: bytes, as: UTF8.self)
        guard Data(content.utf8) == bytes, isAllowedText(content)
        else { throw LocalWorkspaceError.unsafeEntry }
        return content
    }

    /// No mutation: UI must show both versions to the owner.
    public func preview(name: String, text: String) throws -> LocalWorkspacePreview {
        try validateName(name)
        guard isAllowedText(text),
              text.utf8.count <= Self.maximumTextBytes
        else { throw LocalWorkspaceError.invalidText }
        return LocalWorkspacePreview(name: name, previous: try read(name: name), proposed: text)
    }

    /// Only a separately confirmed, unchanged preview can be written.
    /// This never creates an arbitrary path, runs code, or exports a file.
    public func apply(_ preview: LocalWorkspacePreview, confirmedByOwner: Bool) throws {
        guard confirmedByOwner else { throw LocalWorkspaceError.confirmationRequired }
        try validateName(preview.name)
        guard isAllowedText(preview.proposed),
              preview.proposed.utf8.count <= Self.maximumTextBytes
        else { throw LocalWorkspaceError.invalidText }
        // Swift String equality is Unicode-canonical, not byte-exact. A file
        // changed to a different UTF-8 representation must invalidate the preview.
        let current = try read(name: preview.name)
        guard current.map({ Data($0.utf8) }) == preview.previous.map({ Data($0.utf8) }) else {
            throw LocalWorkspaceError.stalePreview
        }
        // A newly saved note must not make the bounded local search unusable.
        // Existing notes remain editable at capacity. No implicit eviction.
        if current == nil {
            let inventory = try scanForSearch()
            guard inventory.names.count < LocalWorkspaceSearch.maximumNotes,
                  inventory.visited < Self.maximumDirectoryEntries else {
                throw LocalWorkspaceError.workspaceCapacityExceeded
            }
        }
        // Stage in a private directory on the same filesystem. Set protection
        // before publication, so failure cannot replace the previous note.
        // This is still a single-owner UI safeguard, not a multiprocess CAS.
        let staging = directory.appendingPathComponent(".stage-" + UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        defer { try? fileManager.removeItem(at: staging) }
        let candidate = staging.appendingPathComponent("note")
        #if os(iOS)
        try Data(preview.proposed.utf8).write(to: candidate, options: [.withoutOverwriting, .completeFileProtection])
        #else
        try Data(preview.proposed.utf8).write(to: candidate, options: .withoutOverwriting)
        #endif
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: candidate.path)
        // Same-volume rename is atomic. No throwing operation follows a
        // successful publication, so the caller cannot report a false failure.
        let destination = fileURL(preview.name)
        guard rename(candidate.path, destination.path) == 0 else {
            throw LocalWorkspaceError.unsafeEntry
        }
    }

    private func fileURL(_ name: String) -> URL {
        directory.appendingPathComponent(name + ".txt", isDirectory: false)
    }

    private func ensureDirectory() throws {
        if !fileManager.fileExists(atPath: directory.path) {
            guard createDirectoryIfMissing else { throw LocalWorkspaceError.unsafeEntry }
            try fileManager.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let properties = try directory.resourceValues(
            forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
        )
        guard properties.isDirectory == true, properties.isSymbolicLink != true else {
            throw LocalWorkspaceError.unsafeEntry
        }
    }

    private func requireRegularFile(_ url: URL) throws {
        let properties = try url.resourceValues(
            forKeys: [.isRegularFileKey, .isSymbolicLinkKey]
        )
        guard properties.isRegularFile == true, properties.isSymbolicLink != true else {
            throw LocalWorkspaceError.unsafeEntry
        }
        // A hardlink is a regular file and bypasses the symlink guard.
        // Never allow a workspace entry to alias another file, even within
        // the app's sandbox. Missing link-count evidence also fails closed.
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        guard let links = attributes[.referenceCount] as? NSNumber,
              links.intValue == 1 else {
            throw LocalWorkspaceError.unsafeEntry
        }
    }

    private func validateName(_ name: String) throws {
        guard (1...32).contains(name.utf8.count),
              name.utf8.allSatisfy({ byte in
                  (65...90).contains(byte) || (97...122).contains(byte)
                    || (48...57).contains(byte) || byte == 95 || byte == 45
              })
        else { throw LocalWorkspaceError.invalidName }
    }

    private func isAllowedText(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy {
            let value = $0.value
            return value == 9 || value == 10 || value == 13 ||
                (value >= 32 && !(127...159).contains(value))
        }
    }
}
