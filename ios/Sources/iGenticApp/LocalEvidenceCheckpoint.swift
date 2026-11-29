import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// One durable read-only attempt, metadata only. Restart requires fresh input
/// and a new ID; no previous query, path, evidence or authority is restored.
/// Not power-loss durable; requires a trusted owner-private directory.
public struct LocalEvidenceCheckpoint: Sendable {
    public enum Failure: Error, Equatable { case unsafeDirectory, busy, invalid, recoveryRequired, staleRecovery }
    public struct Record: Codable, Equatable, Sendable {
        public enum Status: String, Codable, Sendable { case running, completed, stopped }
        let schema: Int
        public let id: UUID
        public internal(set) var status: Status
        public internal(set) var stages: [LocalEvidenceTask.Step]

        var valid: Bool {
            let order = LocalEvidenceTask.plan
            return schema == 1 && stages.count <= order.count
                && stages == Array(order.prefix(stages.count))
                && (status != .completed || stages == order)
        }
    }

    private let directory: URL
    private var url: URL { directory.appendingPathComponent("evidence-task.json") }
    public init(directory: URL) { self.directory = directory }

    private func lock() throws -> Int32 {
        var info = stat()
        guard directory.isFileURL, lstat(directory.path, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else { throw Failure.unsafeDirectory }
        let fd = open(url.appendingPathExtension("lock").path,
            O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.busy }
        var meta = stat()
        guard fstat(fd, &meta) == 0, meta.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              meta.st_uid == geteuid(), meta.st_nlink == 1, meta.st_mode & 0o077 == 0,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            _ = close(fd); throw Failure.busy
        }
        return fd
    }

    private func encode(_ record: Record) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(record)
    }

    private func load() throws -> Record? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw Failure.invalid
        }
        defer { _ = close(fd) }
        var meta = stat()
        guard fstat(fd, &meta) == 0, meta.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              meta.st_uid == geteuid(), meta.st_nlink == 1, meta.st_mode & 0o077 == 0,
              (1...2048).contains(meta.st_size) else { throw Failure.invalid }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let bytes = try handle.read(upToCount: 2049) ?? Data()
        guard bytes.count == Int(meta.st_size),
              let record = try? JSONDecoder().decode(Record.self, from: bytes),
              record.valid, try encode(record) == bytes else { throw Failure.invalid }
        return record
    }

    private func save(_ record: Record) throws {
        guard record.valid else { throw Failure.invalid }
        let bytes = try encode(record)
        guard bytes.count <= 2048 else { throw Failure.invalid }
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
        guard rename(candidate.path, url.path) == 0 else { throw Failure.invalid }
    }

    public func snapshot() throws -> Record? {
        let fd = try lock()
        defer { _ = close(fd) }
        return try load()
    }

    public func run(query: String, mode: LocalEvidenceTask.Mode, workspace: URL,
                    restartID: UUID? = nil) throws -> LocalEvidenceTask.Result {
        try Task.checkCancellation()
        let fd = try lock()
        defer { _ = close(fd) }
        let prior = try load()
        if let restartID {
            guard prior?.id == restartID, prior?.status == .running else { throw Failure.staleRecovery }
        } else if prior?.status == .running { throw Failure.recoveryRequired }
        try Task.checkCancellation()
        var record = Record(schema: 1, id: UUID(), status: .running, stages: [])
        try save(record)
        let result: LocalEvidenceTask.Result
        do {
            result = try LocalEvidenceTask.run(query: query, mode: mode, workspace: workspace) { stage in
                var next = record
                next.stages.append(stage)
                try save(next)
                record = next
            }
            try Task.checkCancellation()
            guard result.completed == record.stages, record.stages == LocalEvidenceTask.plan else { throw Failure.invalid }
        } catch {
            record.status = .stopped
            try save(record)
            throw error
        }
        record.status = .completed
        try save(record)
        return result
    }
}
