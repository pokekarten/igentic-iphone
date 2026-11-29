import Foundation
import AgentCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Explicit retention of completed mixed-plan metadata. Separate from notes,
/// task queues and model context. No raw inputs, evidence or authority stored.
struct LocalMixedTaskHistory: Sendable {
    typealias Entry = LocalMixedReadPlan.Receipt
    static let capacity = 32
    enum Failure: Error, Equatable { case confirmationRequired, denied, full, duplicate, missing, invalid }
    // Keep the generic record module-internal, like LocalEvidenceQueue.Record.
    // Apple Swift 6.4 emitted invalid external linkage for the private nested type.
    struct Record: LocalEvidenceStateRecord {
        let schema: Int
        var entries: [Entry]
        var valid: Bool {
            schema == 1 && entries.count <= LocalMixedTaskHistory.capacity &&
            entries.allSatisfy(\.valid) && Set(entries.map(\.id)).count == entries.count
        }
    }
    private let directory: URL
    private let storage: LocalEvidenceStateFile<Record>

    init(directory: URL = Self.defaultDirectory()) {
        self.directory = directory
        storage = .init(directory: directory, filename: "mixed-task-history.json", maxBytes: 16384)
    }
    static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iGentic/TaskHistory", isDirectory: true)
    }
    private func exists() throws -> Bool {
        guard directory.isFileURL else { throw Failure.invalid }
        var info = stat()
        if lstat(directory.path, &info) == 0 { return true }
        if errno == ENOENT { return false }
        throw Failure.invalid
    }
    private func load() throws -> Record { try storage.load() ?? .init(schema: 1, entries: []) }

    private func authorize(_ risk: ActionRisk, confirmedByOwner: Bool = false) throws {
        let classification = DataClassification(level: .contextualPrivateData, reason: "Local task metadata")
        let decision = PolicyEngine().decide(.init(privacyMode: .localOnly, dataClassification: classification,
            actionRisk: risk, requestedDelegationTarget: .localDevice))
        guard decision.isAllowed else { throw Failure.denied }
        if risk.requiresApproval && !confirmedByOwner { throw Failure.confirmationRequired }
        if decision.requiresApproval {
            let receipt = ApprovalManager(defaultStatus: confirmedByOwner ? .approved : .pending).approvalReceipt(for: .init(
                taskSummary: "Local task history", dataClassification: classification, actionRisk: risk, reason: decision.reason))
            guard receipt.status == .approved else { throw Failure.denied }
        }
    }

    func snapshot() throws -> [Entry] {
        try authorize(.read)
        try Task.checkCancellation()
        guard try exists() else { return [] }
        let fd = try storage.lock(); defer { _ = close(fd) }
        return try load().entries
    }

    /// Advisory counts only. No timestamps, receipt IDs, goals or source text.
    /// Retained successful runs are a selected sample, not a success rate.
    struct PlanningSummary: Equatable, Sendable {
        let retained: Int
        let searchOnly: Int
        let noteOnly: Int
        let searchThenNote: Int
        let noteThenSearch: Int
        let skippedSearch: Int
        let skippedNote: Int

        var promptContext: String {
            "Retained runs: \(retained); search only: \(searchOnly); note only: \(noteOnly); search then note: \(searchThenNote); note then search: \(noteThenSearch); skipped search: \(skippedSearch); skipped note: \(skippedNote)."
        }
    }

    func planningSummary() throws -> PlanningSummary {
        let entries = try snapshot()
        return .init(retained: entries.count,
            searchOnly: entries.filter { $0.completed == [.search] }.count,
            noteOnly: entries.filter { $0.completed == [.note] }.count,
            searchThenNote: entries.filter { $0.completed == [.search, .note] }.count,
            noteThenSearch: entries.filter { $0.completed == [.note, .search] }.count,
            skippedSearch: entries.filter { $0.skipped == .search }.count,
            skippedNote: entries.filter { $0.skipped == .note }.count)
    }

    /// No implicit retention or eviction. A full history requires explicit removal or clear.
    func append(_ entry: Entry, confirmedByOwner: Bool) throws {
        try authorize(.execute, confirmedByOwner: confirmedByOwner)
        try Task.checkCancellation()
        guard entry.valid else { throw Failure.invalid }
        if try !exists() {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                   attributes: [.posixPermissions: 0o700])
        }
        let fd = try storage.lock(); defer { _ = close(fd) }
        #if os(iOS)
        var url = directory
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        #endif
        var record = try load()
        guard !record.entries.contains(where: { $0.id == entry.id }) else { throw Failure.duplicate }
        guard record.entries.count < Self.capacity else { throw Failure.full }
        record.entries.append(entry)
        try Task.checkCancellation()
        try storage.save(record)
    }

    /// Remove one exact retained receipt; stale IDs never remove another entry.
    /// Logical removal only, with the same approval and storage checks as clear.
    func remove(id: UUID, confirmedByOwner: Bool) throws {
        try authorize(.destructive, confirmedByOwner: confirmedByOwner)
        try Task.checkCancellation()
        guard try exists() else { throw Failure.missing }
        let fd = try storage.lock(); defer { _ = close(fd) }
        var record = try load()
        guard let index = record.entries.firstIndex(where: { $0.id == id }) else { throw Failure.missing }
        record.entries.remove(at: index)
        try Task.checkCancellation()
        try storage.save(record)
    }

    /// Clears the retained record, not source notes or task queues. This is
    /// logical removal, not forensic erasure or backup deletion.
    func clear(confirmedByOwner: Bool) throws {
        try authorize(.destructive, confirmedByOwner: confirmedByOwner)
        try Task.checkCancellation()
        guard try exists() else { return }
        let fd = try storage.lock(); defer { _ = close(fd) }
        _ = try load() // corrupt/unsafe records fail closed
        try Task.checkCancellation()
        try storage.save(.init(schema: 1, entries: []))
    }
}
