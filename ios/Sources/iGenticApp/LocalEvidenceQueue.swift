import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// FIFO admission for local evidence tasks. A queued slot conveys no authority:
/// the owner supplies fresh input and workspace for each attempt. No raw input,
/// paths or evidence are persisted. A running attempt blocks later slots.
public struct LocalEvidenceQueue: Sendable {
    public static let capacity = 16
    public enum Failure: Error, Equatable { case full, notNext, recoveryRequired, staleRecovery, invalid, unfinishedJobs }
    public struct Job: Codable, Equatable, Sendable {
        public enum Status: String, Codable, Sendable { case pending, running, completed, stopped, cancelled }
        public let id: UUID
        public internal(set) var attempt: UUID?
        public internal(set) var status: Status
        public internal(set) var stages: [LocalEvidenceTask.Step]

        var terminal: Bool { status == .completed || status == .stopped || status == .cancelled }
        var valid: Bool {
            let plan = LocalEvidenceTask.plan
            guard stages.count <= plan.count, stages == Array(plan.prefix(stages.count)) else { return false }
            switch status {
            case .pending: return attempt == nil && stages.isEmpty
            case .running, .stopped: return attempt != nil
            case .cancelled: return attempt != nil || stages.isEmpty
            case .completed: return attempt != nil && stages == plan
            }
        }
    }
    struct Record: LocalEvidenceStateRecord {
        let schema: Int
        var jobs: [Job]
        var valid: Bool {
            guard schema == 1, jobs.count <= LocalEvidenceQueue.capacity,
                  jobs.allSatisfy(\.valid), Set(jobs.map(\.id)).count == jobs.count else { return false }
            let attempts = jobs.compactMap(\.attempt)
            guard Set(attempts).count == attempts.count else { return false }
            // Terminal prefix, at most one running slot, then pending suffix.
            let unfinished = jobs.drop(while: \.terminal)
            return unfinished.dropFirst().allSatisfy { $0.status == .pending }
                && unfinished.first?.terminal != true
        }
    }

    private let storage: LocalEvidenceStateFile<Record>
    public init(directory: URL) {
        storage = .init(directory: directory, filename: "evidence-queue.json", maxBytes: 16384)
    }
    private func load() throws -> Record { try storage.load() ?? .init(schema: 1, jobs: []) }

    public func snapshot() throws -> [Job] {
        let fd = try storage.lock(); defer { _ = close(fd) }
        return try load().jobs
    }
    public func enqueue() throws -> Job {
        try Task.checkCancellation()
        let fd = try storage.lock(); defer { _ = close(fd) }
        var record = try load()
        guard record.jobs.count < Self.capacity else { throw Failure.full }
        let job = Job(id: UUID(), attempt: nil, status: .pending, stages: [])
        record.jobs.append(job)
        try storage.save(record)
        return job
    }
    /// Reserve a whole new batch in one atomic metadata update. Do not mix
    /// a new submission with existing unfinished work.
    func reserveBatch(count: Int) throws -> [Job] {
        try Task.checkCancellation()
        guard (1...Self.capacity).contains(count) else { throw Failure.invalid }
        let fd = try storage.lock(); defer { _ = close(fd) }
        var record = try load()
        guard record.jobs.allSatisfy(\.terminal) else { throw Failure.unfinishedJobs }
        guard record.jobs.count <= Self.capacity - count else { throw Failure.full }
        let jobs = (0..<count).map { _ in Job(id: UUID(), attempt: nil, status: .pending, stages: []) }
        record.jobs.append(contentsOf: jobs)
        try Task.checkCancellation()
        try storage.save(record)
        return jobs
    }

    /// Explicitly remove terminal metadata only, never queued or running work.
    public func pruneFinished() throws -> Int {
        let fd = try storage.lock(); defer { _ = close(fd) }
        var record = try load()
        let count = record.jobs.count
        record.jobs.removeAll(where: \.terminal)
        try storage.save(record)
        return count - record.jobs.count
    }

    /// Abandon the first unfinished slot; a live worker holds the lock.
    public func cancelNext(id: UUID, attempt: UUID? = nil) throws -> Job {
        try Task.checkCancellation()
        let fd = try storage.lock(); defer { _ = close(fd) }
        var record = try load()
        guard let index = record.jobs.firstIndex(where: { !$0.terminal }), record.jobs[index].id == id else {
            throw Failure.notNext
        }
        guard record.jobs[index].attempt == attempt else { throw Failure.staleRecovery }
        try Task.checkCancellation()
        record.jobs[index].status = .cancelled
        try storage.save(record)
        return record.jobs[index]
    }

    public func runNext(id: UUID, query: String, mode: LocalEvidenceTask.Mode, workspace: URL,
                        restartAttempt: UUID? = nil) throws -> LocalEvidenceTask.Result {
        try Task.checkCancellation()
        let fd = try storage.lock(); defer { _ = close(fd) }
        var record = try load()
        guard let index = record.jobs.firstIndex(where: { !$0.terminal }), record.jobs[index].id == id else {
            throw Failure.notNext
        }
        let job = record.jobs[index]
        if let restartAttempt {
            guard job.status == .running, job.attempt == restartAttempt else { throw Failure.staleRecovery }
        } else if job.status == .running { throw Failure.recoveryRequired }
        try Task.checkCancellation()
        record.jobs[index].attempt = UUID()
        record.jobs[index].status = .running
        record.jobs[index].stages = []
        try storage.save(record)
        let result: LocalEvidenceTask.Result
        do {
            result = try LocalEvidenceTask.run(query: query, mode: mode, workspace: workspace) { step in
                var next = record
                next.jobs[index].stages.append(step)
                try storage.save(next)
                record = next
            }
            try Task.checkCancellation()
            guard result.completed == record.jobs[index].stages,
                  result.completed == LocalEvidenceTask.plan else { throw Failure.invalid }
        } catch {
            record.jobs[index].status = .stopped
            try storage.save(record)
            throw error
        }
        record.jobs[index].status = .completed
        try storage.save(record)
        return result
    }
}
