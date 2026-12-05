import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Private metadata only. A surviving running record is interrupted, not a
/// receipt. The caller must independently obtain fresh owner input on restart.
@MainActor
final class AgentLoopLocalTaskJournal {
    enum Failure: Error, Equatable { case busy, invalid, recoveryRequired, staleRecovery }
    struct Record: Codable, Equatable, Sendable {
        enum Status: String, Codable, Sendable { case running, completed, stopped }
        let schema: Int
        let id: UUID
        var status: Status
        var stages: [AgentLoopLocalTaskController.Stage]

        var valid: Bool {
            let order: [AgentLoopLocalTaskController.Stage] = [.diagnostics, .document]
            return schema == 1 && stages.count <= order.count
                && stages == Array(order.prefix(stages.count))
                && (status != .completed || stages == order)
        }
    }

    private let url: URL
    init(url: URL = defaultURL()) { self.url = url }
    static func defaultURL() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iGentic", isDirectory: true)
            .appendingPathComponent("native-keyword-task-v1.json")
    }

    private func lock() throws -> Int32 {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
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

    func snapshot() throws -> Record? {
        let fd = try lock()
        defer { _ = close(fd) }
        return try load()
    }

    /// Explicitly discard an interrupted attempt. Does not execute a tool.
    func abandon(id: UUID) throws {
        let fd = try lock()
        defer { _ = close(fd) }
        guard var record = try load(), record.id == id, record.status == .running
        else { throw Failure.staleRecovery }
        record.status = .stopped
        try save(record)
    }

    /// Hold a cooperative lease throughout the operation. Restart always
    /// creates a fresh attempt and never reuses prior private results.
    /// Not power-loss durability or protection against a hostile parent directory.
    func run(restartID: UUID? = nil,
             operation: @MainActor (@MainActor (AgentLoopLocalTaskController.Stage) throws -> Void)
                 async -> AgentLoopLocalTaskController.Result) async throws
        -> AgentLoopLocalTaskController.Result {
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
        var acceptingProgress = true
        let result = await operation { stage in
            guard acceptingProgress, !Task.isCancelled else { throw Failure.invalid }
            var next = record
            next.stages.append(stage)
            try self.save(next)
            record = next
        }
        acceptingProgress = false
        guard result.attemptID == nil, result.completed == record.stages else { throw Failure.invalid }
        if result.outcome == .completed {
            guard !Task.isCancelled, record.stages == [.diagnostics, .document],
                  result.localDiagnostics?.isEmpty == false, !result.localExcerpts.isEmpty
            else { throw Failure.invalid }
            record.status = .completed
        } else {
            guard result.localDiagnostics == nil, result.localExcerpts.isEmpty else { throw Failure.invalid }
            record.status = .stopped
        }
        try save(record)
        var published = result
        published.attemptID = record.id
        return published
    }
}
