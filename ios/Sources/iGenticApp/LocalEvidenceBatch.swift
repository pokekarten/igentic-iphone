import Foundation

/// One owner-supplied, in-memory batch of read-only tasks. The queue retains
/// metadata only; the manifest is neither stored nor accepted from a model.
public enum LocalEvidenceBatch {
    public static let maximumInputBytes = 8192
    public enum Failure: Error, Equatable { case invalidInput, notPendingPrefix }
    public struct Request: Sendable {
        public let id: UUID
        public let mode: LocalEvidenceTask.Mode
        public let query: String
    }

    /// All input is parsed before the first task executes. No per-job paths,
    /// restart authority, arbitrary tools or unrecognized fields are accepted.
    public static func decode(_ data: Data) throws -> [Request] {
        guard (1...maximumInputBytes).contains(data.count),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              (1...LocalEvidenceQueue.capacity).contains(rows.count) else { throw Failure.invalidInput }
        var ids = Set<UUID>()
        return try rows.map { row in
            guard Set(row.keys) == ["id", "mode", "query"],
                  let rawID = row["id"] as? String, let id = UUID(uuidString: rawID), ids.insert(id).inserted,
                  let rawMode = row["mode"] as? String, let mode = LocalEvidenceTask.Mode(rawValue: rawMode),
                  let query = row["query"] as? String else { throw Failure.invalidInput }
            // Reuse the production query parser without reading any workspace.
            try validate(query: query, mode: mode)
            return .init(id: id, mode: mode, query: query)
        }
    }

    /// New submission without preallocated IDs. All rows are validated before
    /// the queue changes; the caller receives the reserved IDs in input order.
    public static func submit(_ data: Data, queue: LocalEvidenceQueue, workspace: URL,
                              reserved: ([UUID]) throws -> Void,
                              deliver: (UUID, LocalEvidenceTask.Result) throws -> Void) throws {
        guard (1...maximumInputBytes).contains(data.count),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              (1...LocalEvidenceQueue.capacity).contains(rows.count) else { throw Failure.invalidInput }
        let inputs: [(LocalEvidenceTask.Mode, String)] = try rows.map { row in
            guard Set(row.keys) == ["mode", "query"],
                  let rawMode = row["mode"] as? String, let mode = LocalEvidenceTask.Mode(rawValue: rawMode),
                  let query = row["query"] as? String else { throw Failure.invalidInput }
            try validate(query: query, mode: mode)
            return (mode, query)
        }
        let jobs = try queue.reserveBatch(count: inputs.count)
        try reserved(jobs.map(\.id))
        let requests = zip(jobs, inputs).map { Request(id: $0.0.id, mode: $0.1.0, query: $0.1.1) }
        try run(requests, queue: queue, workspace: workspace, deliver: deliver)
    }

    // Adaptive searches must be valid for their all-terms fallback before any work.
    private static func validate(query: String, mode: LocalEvidenceTask.Mode) throws {
        _ = try LocalWorkspaceSearch.validateQuery(query, mode: mode == .literal ? .literal : .allTerms)
    }

    /// Each runNext rechecks the ID and policy under the existing lock. Stop
    /// on the first failure; earlier results stay delivered, later slots stay
    /// pending unless another authorized process changes them independently.
    public static func run(_ requests: [Request], queue: LocalEvidenceQueue, workspace: URL,
                           deliver: (UUID, LocalEvidenceTask.Result) throws -> Void) throws {
        try Task.checkCancellation()
        guard (1...LocalEvidenceQueue.capacity).contains(requests.count) else { throw Failure.invalidInput }
        let pending = Array(try queue.snapshot().filter { !$0.terminal }.prefix(requests.count))
        guard pending.map(\.id) == requests.map(\.id), pending.allSatisfy({ $0.status == .pending }) else {
            throw Failure.notPendingPrefix
        }
        for request in requests {
            try Task.checkCancellation()
            let result = try queue.runNext(id: request.id, query: request.query, mode: request.mode, workspace: workspace)
            try deliver(request.id, result)
        }
    }
}
