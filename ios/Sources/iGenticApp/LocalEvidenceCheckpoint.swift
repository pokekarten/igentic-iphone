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
    public struct Record: LocalEvidenceStateRecord, Equatable, Sendable {
        public enum Status: String, Codable, Sendable { case running, completed, stopped, cancelled }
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

    private let storage: LocalEvidenceStateFile<Record>
    public init(directory: URL) {
        storage = .init(directory: directory, filename: "evidence-task.json", maxBytes: 2048)
    }

    public func snapshot() throws -> Record? {
        let fd = try storage.lock()
        defer { _ = close(fd) }
        return try storage.load()
    }

    /// Abandon a persisted running attempt without re-executing its task.
    public func cancel(id: UUID) throws -> Record {
        try Task.checkCancellation()
        let fd = try storage.lock(); defer { _ = close(fd) }
        guard var record = try storage.load(), record.id == id, record.status == .running else {
            throw Failure.staleRecovery
        }
        try Task.checkCancellation()
        record.status = .cancelled
        try storage.save(record)
        return record
    }

    public func run(query: String, mode: LocalEvidenceTask.Mode, workspace: URL,
                    restartID: UUID? = nil) throws -> LocalEvidenceTask.Result {
        try Task.checkCancellation()
        let fd = try storage.lock()
        defer { _ = close(fd) }
        let prior = try storage.load()
        if let restartID {
            guard prior?.id == restartID, prior?.status == .running else { throw Failure.staleRecovery }
        } else if prior?.status == .running { throw Failure.recoveryRequired }
        try Task.checkCancellation()
        var record = Record(schema: 1, id: UUID(), status: .running, stages: [])
        try storage.save(record)
        let result: LocalEvidenceTask.Result
        do {
            result = try LocalEvidenceTask.run(query: query, mode: mode, workspace: workspace) { stage in
                var next = record
                next.stages.append(stage)
                try storage.save(next)
                record = next
            }
            try Task.checkCancellation()
            guard result.completed == record.stages, record.stages == LocalEvidenceTask.plan else { throw Failure.invalid }
        } catch {
            record.status = .stopped
            try storage.save(record)
            throw error
        }
        record.status = .completed
        try storage.save(record)
        return result
    }
}
