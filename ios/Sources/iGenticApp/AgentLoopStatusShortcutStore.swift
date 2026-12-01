import Foundation
import AgentCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum AgentLoopStatusShortcutError: Error, Equatable {
    case busy
    case existingPendingTask
    case missingTask
    case invalidStoredTask
    case taskMismatch
    case expired
    case rejected
    case uncertainRead
    case alreadyFinished
}

/// One bounded on-device Shortcuts task. The task ID correlates responses;
/// it is NOT authorization, owner approval, or a cryptographic device receipt.
public enum AgentLoopStatusShortcutStage: String, Codable, Sendable {
    case awaitingStatus
    case readAttempted
    case awaitingFinish
    case finished
    case rejected
    case expired

    /// Human-facing text keeps an uncertain read distinct from an expired
    /// untouched proposal, and never asserts a physical device receipt.
    public var ownerStatusText: String {
        switch self {
        case .awaitingStatus:
            return "Wartet auf einen Statusvorschlag (nur lokal)."
        case .readAttempted:
            return "Statusabfrage ungewiss: möglicherweise bereits gelesen. Nicht automatisch wiederholen."
        case .awaitingFinish:
            return "Lokaler Status gelesen; Kurzbefehle-Abschluss noch offen."
        case .finished:
            return "Lokaler Status-Loop abgeschlossen. Keine Fernaktion bestätigt."
        case .rejected:
            return "Modellvorschlag abgelehnt; keine neue Ausführung."
        case .expired:
            return "Auftrag abgelaufen; der bisherige Status-Loop ist nicht mehr fortsetzbar."
        }
    }
}

/// Local owner-facing correlation metadata, never a model prompt or authorization.
public struct AgentLoopStatusShortcutOwnerSnapshot: Equatable, Sendable {
    public let taskID: String
    public let stage: AgentLoopStatusShortcutStage
}

private struct AgentLoopStatusShortcutJournal: Codable {
    let schema: Int
    let id: UUID
    let createdAt: Date
    var stage: AgentLoopStatusShortcutStage
}

private struct AgentLoopReviewedAction: Decodable {
    let schema: Int
    let taskId: String?
    let decision: String
    let nextAction: String
    let approved: Bool
    let executed: Bool
}

private struct AgentLoopStatusShortcutTicket: Encodable {
    let schema = 1
    let taskId: String
    let prompt = """
    Gib ausschließlich dieses JSON zurück, ohne Markdown oder weitere Schlüssel:
    {"action":"status.read"}
    Es wird damit nur ein begrenzter Status-Lesevorgang in der iGentic-App vorgeschlagen.
    Du kannst keine iPhone-Aktion freigeben oder ausführen.
    """
}

private struct AgentLoopStatusShortcutResult: Encodable {
    let schema = 1
    let taskId: String
    let stage: String
    let localStatusRead: Bool
    let remoteActionExecuted = false
    let ownerApproved = false
    let observation: String?
    let nextPrompt: String?
}

/// Real, cross-invocation Shortcuts handoff. Persistent state only; no model,
/// network, remote host or external tool invocation is performed in this type.
/// An OS-managed advisory file lock serializes participating App Intent
/// processes and releases automatically on process exit. Independently, the
/// durable readAttempted marker stops speculative re-execution after a crash.
@MainActor
public final class AgentLoopStatusShortcutStore {
    public static let ttl: TimeInterval = 300
    private let fileURL: URL
    private let clock: () -> Date
    private var lockURL: URL {
        fileURL.deletingLastPathComponent()
            .appendingPathComponent("shortcuts-status-loop-v1.lock")
    }

    public init(fileURL: URL = defaultFileURL(), clock: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.clock = clock
    }

    public static func defaultFileURL() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iGentic", isDirectory: true)
            .appendingPathComponent("shortcuts-status-loop-v1.json")
    }

    /// Only fixed non-personal instructions are returned for a Shortcut's
    /// optional "Use Model" action. The task ID is not inserted in the prompt.
    public func begin() throws -> String {
        try encode(AgentLoopStatusShortcutTicket(taskId: beginTask()))
    }

    public func runDeterministicStatusLoop(statusReader: () -> AgentLoopLocalStatus) throws -> String {
        let taskID = try beginTask()
        return try advance(taskID: taskID, modelReply: #"{"action":"status.read"}"#,
                           finishAfterRead: true, statusReader: statusReader)
    }

    private func beginTask() throws -> String {
        try withClaim {
            let now = clock()
            guard now.timeIntervalSince1970.isFinite else {
                throw AgentLoopStatusShortcutError.invalidStoredTask
            }
            if let current = try load() {
                let age = now.timeIntervalSince(current.createdAt)
                guard age >= 0 else { throw AgentLoopStatusShortcutError.invalidStoredTask }
                if age < Self.ttl,
                   [.awaitingStatus, .readAttempted, .awaitingFinish].contains(current.stage) {
                    throw AgentLoopStatusShortcutError.existingPendingTask
                }
            }
            let journal = AgentLoopStatusShortcutJournal(
                schema: 1, id: UUID(), createdAt: now, stage: .awaitingStatus
            )
            try save(journal)
            return journal.id.uuidString.lowercased()
        }
    }

    /// First model reply can request only status.read, the second only finish.
    /// The pending read is marked on disk BEFORE calling the status reader:
    /// a crash cannot cause a speculative automatic second read.
    public func advance(
        taskID: String, modelReply: String,
        finishAfterRead: Bool = false,
        statusReader: () -> AgentLoopLocalStatus
    ) throws -> String {
        try withClaim {
            guard var state = try load() else {
                throw AgentLoopStatusShortcutError.missingTask
            }
            guard taskID == state.id.uuidString.lowercased() else {
                throw AgentLoopStatusShortcutError.taskMismatch
            }
            // A crash may occur after readAttempted was persisted and after
            // the status reader observed a real device. Its uncertainty takes
            // priority over TTL, and must not be rewritten as simple expiry.
            // Terminal outcomes are historical facts, not actionable tickets.
            // A delayed response or clock rollback must never rewrite a
            // completed or rejected task to expired.
            switch state.stage {
            case .readAttempted: throw AgentLoopStatusShortcutError.uncertainRead
            case .finished: throw AgentLoopStatusShortcutError.alreadyFinished
            case .rejected: throw AgentLoopStatusShortcutError.rejected
            case .expired: throw AgentLoopStatusShortcutError.expired
            case .awaitingStatus, .awaitingFinish: break
            }
            let age = clock().timeIntervalSince(state.createdAt)
            guard age >= 0, age < Self.ttl else {
                state.stage = .expired
                try save(state)
                throw AgentLoopStatusShortcutError.expired
            }

            let checked = AgentLoopModelHandoff.review(
                taskID: taskID, modelReply: modelReply
            )
            guard let data = checked.data(using: .utf8),
                  let model = try? JSONDecoder().decode(AgentLoopReviewedAction.self, from: data),
                  model.schema == 1,
                  model.taskId == taskID,
                  !model.approved, !model.executed else {
                state.stage = .rejected
                try save(state)
                throw AgentLoopStatusShortcutError.rejected
            }

            if state.stage == .awaitingStatus {
                guard model.decision == "previewOnly",
                      model.nextAction == "status.read" else {
                    state.stage = .rejected
                    try save(state)
                    throw AgentLoopStatusShortcutError.rejected
                }
                let decision = PolicyEngine().decide(PolicyRequest(
                    privacyMode: .localOnly,
                    dataClassification: DataClassification(
                        level: .contextualPrivateData,
                        reason: "Owner-configured Shortcuts coarse local status read."
                    ),
                    actionRisk: .read,
                    requestedDelegationTarget: .localDevice
                ))
                guard decision.isAllowed && !decision.requiresApproval else {
                    state.stage = .rejected
                    try save(state)
                    throw AgentLoopStatusShortcutError.rejected
                }
                // Crash window: no reader is invoked again after this marker.
                state.stage = .readAttempted
                try save(state)
                // The checkpoint write may consume the remaining deadline.
                // Keep the durable uncertainty marker, but never start a late read.
                let ageBeforeRead = clock().timeIntervalSince(state.createdAt)
                guard ageBeforeRead >= age, ageBeforeRead < Self.ttl else {
                    throw AgentLoopStatusShortcutError.expired
                }
                let summary = statusReader().shortcutSummary
                // The in-app read may finish after the task has expired, or
                // after the system clock has moved backwards. Keep the
                // persisted attempt uncertain: do not export stale status,
                // mark it successful, or allow a speculative second read.
                let ageAfterRead = clock().timeIntervalSince(state.createdAt)
                guard ageAfterRead >= ageBeforeRead, ageAfterRead < Self.ttl else {
                    throw AgentLoopStatusShortcutError.expired
                }
                state.stage = finishAfterRead ? .finished : .awaitingFinish
                try save(state)
                return try encode(AgentLoopStatusShortcutResult(
                    taskId: taskID, stage: state.stage.rawValue,
                    localStatusRead: true,
                    observation: summary,
                    nextPrompt: finishAfterRead ? nil : """
                    Antworte ausschließlich mit {"action":"finish"}.
                    Du kannst weder eine Aktion freigeben noch ihren Erfolg behaupten.
                    """
                ))
            }

            guard model.decision == "stopped",
                  model.nextAction == "none" else {
                state.stage = .rejected
                try save(state)
                throw AgentLoopStatusShortcutError.rejected
            }
            state.stage = .finished
            try save(state)
            return try encode(AgentLoopStatusShortcutResult(
                taskId: taskID, stage: "finished",
                localStatusRead: true,
                observation: nil, nextPrompt: nil
            ))
        }
    }

    /// Owner-visible, truthful state, including timeouts while idle. A read
    /// never creates a status observation or retries an uncertain read.
    public func stageForOwner() throws -> AgentLoopStatusShortcutStage? {
        try snapshotForOwner()?.stage
    }

    /// Read the ID and state from the same locked journal record. This does
    /// not execute a tool or imply a physical device or remote receipt.
    public func snapshotForOwner() throws -> AgentLoopStatusShortcutOwnerSnapshot? {
        try withClaim {
            guard var state = try load() else { return nil }
            // An uncertain read is a durable safety marker, not an idle
            // unstarted proposal. Its outcome remains unknown past TTL.
            if [.awaitingStatus, .awaitingFinish].contains(state.stage) {
                let age = clock().timeIntervalSince(state.createdAt)
                if !age.isFinite || age < 0 || age >= Self.ttl {
                    state.stage = .expired
                    try save(state)
                }
            }
            return .init(taskID: state.id.uuidString.lowercased(), stage: state.stage)
        }
    }

    private func withClaim<T>(_ action: () throws -> T) throws -> T {
        let manager = FileManager.default
        let directory = fileURL.deletingLastPathComponent()
        try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        // Keep the lock inode stable: deleting a lock file after unlocking
        // could let two processes lock different inodes under the same name.
        // O_NOFOLLOW rejects a substituted symbolic link.
        let fd = lockURL.path.withCString {
            open($0, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, mode_t(0o600))
        }
        guard fd >= 0 else { throw AgentLoopStatusShortcutError.busy }
        defer { _ = close(fd) }
        var lockMetadata = stat()
        guard fstat(fd, &lockMetadata) == 0,
              (lockMetadata.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              (lockMetadata.st_mode & 0o077) == 0,
              lockMetadata.st_uid == geteuid(), lockMetadata.st_nlink == 1,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            throw AgentLoopStatusShortcutError.busy
        }
        defer { _ = flock(fd, LOCK_UN) }
        return try action()
    }

    /// The persisted schema has exactly four scalar members. Foundation
    /// decoders can discard duplicate keys, including escaped aliases. Count
    /// separators outside JSON strings before decoding; exact keys and value
    /// types are still checked by the existing parsers below.
    private static func hasFourJournalMembers(_ bytes: Data) -> Bool {
        guard String(data: bytes, encoding: .utf8) != nil, !bytes.contains(0) else { return false }
        var inString = false
        var escaped = false
        var members = 0
        for byte in bytes {
            if inString {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { inString = false }
            } else if byte == 34 {
                inString = true
            } else if byte == 58 {
                members += 1
                if members > 4 { return false }
            }
        }
        return !inString && members == 4
    }

    private func load() throws -> AgentLoopStatusShortcutJournal? {
        #if canImport(Darwin) || canImport(Glibc)
        // The journal is read from a pinned inode. Path-based metadata checks
        // followed by Data(contentsOf:) allow substituted symlinks/hardlinks.
        let fd = fileURL.path.withCString {
            open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw AgentLoopStatusShortcutError.invalidStoredTask
        }
        defer { _ = close(fd) }
        var metadata = stat()
        guard fstat(fd, &metadata) == 0,
              (metadata.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              (metadata.st_mode & 0o077) == 0,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_size >= 0,
              metadata.st_size <= 4096 else {
            throw AgentLoopStatusShortcutError.invalidStoredTask
        }
        let bytes: Data
        do {
            // Limit the read itself, not merely the bytes after allocation.
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            bytes = try handle.read(upToCount: 4097) ?? Data()
        } catch {
            throw AgentLoopStatusShortcutError.invalidStoredTask
        }
        var after = stat()
        guard fstat(fd, &after) == 0,
              after.st_nlink == 1, (after.st_mode & 0o077) == 0,
              after.st_uid == geteuid(), after.st_size == metadata.st_size,
              bytes.count <= 4096,
              bytes.count == Int(metadata.st_size),
              Self.hasFourJournalMembers(bytes),
              let payload = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              Set(payload.keys) == Set(["schema", "id", "createdAt", "stage"]),
              let state = try? JSONDecoder().decode(AgentLoopStatusShortcutJournal.self, from: bytes),
              state.schema == 1,
              state.createdAt.timeIntervalSince1970.isFinite else {
            throw AgentLoopStatusShortcutError.invalidStoredTask
        }
        return state
        #else
        throw AgentLoopStatusShortcutError.invalidStoredTask
        #endif
    }

    private func save(_ state: AgentLoopStatusShortcutJournal) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: fileURL.path),
           (try? manager.destinationOfSymbolicLink(atPath: fileURL.path)) != nil {
            throw AgentLoopStatusShortcutError.invalidStoredTask
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(state)
        guard bytes.count <= 4096 else {
            throw AgentLoopStatusShortcutError.invalidStoredTask
        }
        // Preserve the previous checkpoint if preparation fails. Publish
        // only fully protected bytes on the same filesystem under the lease.
        let staging = fileURL.deletingLastPathComponent().appendingPathComponent(
            ".status-stage-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        let candidate = staging.appendingPathComponent("journal.json")
        #if os(iOS)
        try bytes.write(to: candidate, options: [.withoutOverwriting, .completeFileProtection])
        #else
        try bytes.write(to: candidate, options: .withoutOverwriting)
        #endif
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: candidate.path)
        guard rename(candidate.path, fileURL.path) == 0 else {
            throw AgentLoopStatusShortcutError.invalidStoredTask
        }
    }

    private func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
