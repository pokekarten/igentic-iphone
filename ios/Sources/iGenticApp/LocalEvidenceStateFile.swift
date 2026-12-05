import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Shared canonical, bounded metadata persistence; caller holds the lock for
/// an entire read-modify-write transaction. Requires a trusted private parent.
protocol LocalEvidenceStateRecord: Codable { var valid: Bool { get } }
struct LocalEvidenceStateFile<Record: LocalEvidenceStateRecord>: Sendable {
    let directory: URL
    let filename: String
    let maxBytes: Int
    private var url: URL { directory.appendingPathComponent(filename) }

    func lock() throws -> Int32 {
        var info = stat()
        guard directory.isFileURL, lstat(directory.path, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else { throw LocalEvidenceCheckpoint.Failure.unsafeDirectory }
        let fd = open(url.appendingPathExtension("lock").path,
            O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw LocalEvidenceCheckpoint.Failure.busy }
        var meta = stat()
        guard fstat(fd, &meta) == 0, meta.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              meta.st_uid == geteuid(), meta.st_nlink == 1, meta.st_mode & 0o077 == 0,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            _ = close(fd); throw LocalEvidenceCheckpoint.Failure.busy
        }
        return fd
    }

    private func encode(_ record: Record) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(record)
    }

    func load() throws -> Record? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw LocalEvidenceCheckpoint.Failure.invalid
        }
        defer { _ = close(fd) }
        var meta = stat()
        guard fstat(fd, &meta) == 0, meta.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              meta.st_uid == geteuid(), meta.st_nlink == 1, meta.st_mode & 0o077 == 0,
              (1...off_t(maxBytes)).contains(meta.st_size) else { throw LocalEvidenceCheckpoint.Failure.invalid }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let bytes = try handle.read(upToCount: maxBytes + 1) ?? Data()
        guard bytes.count == Int(meta.st_size),
              let record = try? JSONDecoder().decode(Record.self, from: bytes),
              record.valid, try encode(record) == bytes else { throw LocalEvidenceCheckpoint.Failure.invalid }
        return record
    }

    func save(_ record: Record) throws {
        guard record.valid else { throw LocalEvidenceCheckpoint.Failure.invalid }
        let bytes = try encode(record)
        guard bytes.count <= maxBytes else { throw LocalEvidenceCheckpoint.Failure.invalid }
        let manager = FileManager.default
        let staging = url.deletingLastPathComponent().appendingPathComponent(
            ".task-stage-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        let candidate = staging.appendingPathComponent("checkpoint")
        #if os(iOS)
        try bytes.write(to: candidate, options: [.withoutOverwriting, .completeFileProtection])
        #else
        try bytes.write(to: candidate, options: .withoutOverwriting)
        #endif
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: candidate.path)
        guard rename(candidate.path, url.path) == 0 else { throw LocalEvidenceCheckpoint.Failure.invalid }
    }

}
