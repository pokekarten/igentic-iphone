#if os(macOS) || os(Linux)
import Foundation
import AgentCore
#if canImport(FoundationModels)
import FoundationModels
#endif
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Host-only adapter for the bounded, review-only exchange used by iOS.
/// No credentials, tool execution or network client.
@MainActor
public struct HostKIExchange {
    public enum Failure: Error { case unsafeDirectory, invalidInput, policyDenied, modelUnavailable, modelBusy, modelDeadline }
    public enum Stage: String, Codable { case empty, pending, expired, answered }
    public struct Status: Codable {
        public let stage: Stage
        public let taskID: String?
    }
    private let directory: URL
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
        self.directory = directory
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

    /// Only a trusted, explicitly selected in-process adapter is admitted.
    /// A model sees the prompt, never the ID, journal, or filesystem path.
    /// A separate advisory lock excludes simultaneous automatic runs. The
    /// existing store still validates the original ID and expiry on receipt.
    public func run(taskID: UUID, adapter: any HostKITextAdapter) async throws -> String {
        try await run(taskID: taskID, adapter: adapter, sensitivity: .contextualPrivateData)
    }

    public func runOllamaProbe(taskID: UUID, model: HostKIOllamaAdapter.Model) async throws -> String {
        try await runOllamaProbe(taskID: taskID, adapter: HostKIOllamaAdapter(model: model))
    }

    func runOllamaProbe(taskID: UUID, adapter: HostKIOllamaAdapter) async throws -> String {
        try await run(taskID: taskID, adapter: adapter, sensitivity: .publicData)
    }

    private func run(taskID: UUID, adapter: any HostKITextAdapter,
                     sensitivity: DataSensitivityLevel) async throws -> String {
        try Task.checkCancellation()
        try admit(.prepare)
        let lock = directory.appendingPathComponent("host-ki-model.lock").path
        let fd = open(lock, O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.modelBusy }
        defer { _ = close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              info.st_uid == geteuid(), info.st_nlink == 1, info.st_mode & 0o077 == 0,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw Failure.modelBusy }
        defer { _ = flock(fd, LOCK_UN) }
        struct Ticket: Decodable { let schema: Int; let taskId: String; let prompt: String }
        let pending = try JSONDecoder().decode(Ticket.self, from: Data(try ticket().utf8))
        guard pending.schema == 1, pending.taskId == taskID.uuidString.lowercased() else {
            throw AgentLoopExchangeError.mismatchedTaskID
        }
        guard adapter.assess(.init(capability: .textGeneration, dataSensitivity: sensitivity,
                                   allowedExecutionKinds: [.system, .local])).isAccepted else {
            throw Failure.modelUnavailable
        }
        try Task.checkCancellation()
        let start = ContinuousClock.now
        let answer = try await adapter.respond(to: pending.prompt)
        try Task.checkCancellation()
        // Admission deadline, not a hard timeout of arbitrary adapter code.
        guard start.duration(to: .now) < .seconds(120) else { throw Failure.modelDeadline }
        return try receive(answer: answer, taskID: pending.taskId)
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
/// Trusted application code implements this protocol; model text cannot
/// choose or instantiate adapters. Runtime metadata is a policy contract,
/// not a sandbox for arbitrary third-party code.
public protocol HostKITextAdapter: LocalModelRuntime {
    @MainActor func respond(to prompt: String) async throws -> String
}

public struct HostKIAppleAdapter: HostKITextAdapter {
    private let runtime = AppleFoundationModelsRuntime()
    public init() {}
    public var descriptor: LocalModelRuntimeDescriptor { runtime.descriptor }
    public var availability: LocalModelRuntimeAvailability { runtime.availability }

    @MainActor public func respond(to prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard availability == .available else { throw HostKIExchange.Failure.modelUnavailable }
            let session = LanguageModelSession(model: SystemLanguageModel.default, tools: [],
                instructions: "Respond with text only. Never claim to execute a device action.")
            let options = GenerationOptions(maximumResponseTokens: 256)
            return try await session.respond(to: Prompt(prompt), options: options).content
        }
        #endif
        throw HostKIExchange.Failure.modelUnavailable
    }
}
#endif
