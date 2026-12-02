#if os(macOS) || os(Linux)
import Foundation
import AgentCore
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Host-only adapter for the bounded, review-only exchange used by iOS.
/// No model invocation, credentials, tool execution or network client.
@MainActor
public struct HostKIExchange {
    public enum Failure: Error { case unsafeDirectory, invalidInput, policyDenied }
    public enum Stage: String, Codable { case empty, pending, expired, answered }
    public struct Status: Codable {
        public let stage: Stage
        public let taskID: String?
    }
    private let store: AgentLoopShortcutExchangeStore
    private let clock: () -> Date

    public init(directory: URL, clock: @escaping () -> Date = Date.init) throws {
        // Require an existing owner-private directory, as for CLI queues.
        // The operator must select a trusted parent; no model-supplied paths.
        var info = stat()
        guard directory.isFileURL, lstat(directory.path, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            throw Failure.unsafeDirectory
        }
        self.clock = clock
        store = AgentLoopShortcutExchangeStore(
            fileURL: directory.appendingPathComponent("host-ki-exchange-v1.json"), clock: clock)
    }

    private func admit(_ risk: ActionRisk) throws {
        let decision = PolicyEngine().decide(.init(privacyMode: .localOnly,
            dataClassification: .init(level: .contextualPrivateData, reason: "Owner-local host exchange"),
            actionRisk: risk, requestedDelegationTarget: .localDevice))
        guard decision.isAllowed, !decision.requiresApproval else { throw Failure.policyDenied }
    }

    public func status() throws -> Status {
        try admit(.read)
        guard let current = try store.snapshot() else { return .init(stage: .empty, taskID: nil) }
        let age = clock().timeIntervalSince(current.createdAt)
        let stage: Stage = current.isAnswered ? .answered :
            (age >= 0 && age <= AgentLoopShortcutExchangeStore.expiration ? .pending : .expired)
        return .init(stage: stage, taskID: current.id.uuidString.lowercased())
    }

    public func begin(task: String) throws -> String {
        try admit(.prepare)
        return try store.beginTicket(task: task)
    }
    public func ticket() throws -> String {
        try admit(.read)
        return try store.pendingTicket()
    }
    public func receive(answer: String, taskID: String) throws -> String {
        try admit(.prepare)
        return try store.receive(answer: answer, taskID: taskID)
    }
    public func review() throws -> AgentLoopExchange {
        try admit(.read)
        guard let current = try store.snapshot(), current.isAnswered else {
            throw Failure.invalidInput
        }
        return current
    }
    public func followUp(task: String, after id: UUID) throws -> String {
        try admit(.prepare)
        return try store.prepareFollowUp(task: task, after: id)
    }

    /// A pending confirmation cannot discard a subsequently arriving answer.
    public func discard(id: UUID, answered: Bool) throws {
        // Explicit owner housekeeping of this app-owned journal, not a model action.
        try admit(.prepare)
        guard let current = try store.snapshot(), current.id == id,
              current.isAnswered == answered else { throw Failure.invalidInput }
        try store.clear(reviewed: current)
    }
}
#endif
