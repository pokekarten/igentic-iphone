import Foundation

public enum MemoryScope: String, CaseIterable, Sendable {
    case session
    case task
}

public enum MemoryStoreWriteError: Error, Equatable, Sendable {
    case restrictedSensitiveDataNotStorable
    case entryTooLarge
    case scopeCapacityExceeded
}

public struct MemoryEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let scope: MemoryScope
    public let key: String
    public let value: String
    public let dataSensitivity: DataSensitivityLevel
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: UUID = UUID(),
        scope: MemoryScope,
        key: String,
        value: String,
        dataSensitivity: DataSensitivityLevel,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.scope = scope
        self.key = key
        self.value = value
        self.dataSensitivity = dataSensitivity
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Bounded local memory store with observational kernel integration only.
///
/// The store enforces the completed classification design locally. `AgentKernel`
/// may observe aggregate session/task entry counts, but memory keys and values do
/// not participate in policy, approval, routing, delegation, model selection or
/// tool authorization. See `docs/reports/memory-store-classification-design.md`
/// and `docs/reports/memory-store-integration-decision.md`.
public final class MemoryStore: @unchecked Sendable {
    // Payload limits, not a measurement of Swift heap allocation. No implicit eviction.
    public static let maximumEntriesPerScope = 128
    public static let maximumKeyBytes = 128
    public static let maximumValueBytes = 8192
    public static let maximumPayloadBytesPerScope = 131_072

    private static func fitsEntry(key: String, value: String) -> Bool {
        key.utf8.count <= maximumKeyBytes && value.utf8.count <= maximumValueBytes
    }

    private static func fitsScope(_ entries: [String: MemoryEntry], key: String, value: String) -> Bool {
        let existing = entries[key]
        guard existing != nil || entries.count < maximumEntriesPerScope else { return false }
        let current = entries.values.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
        let replaced = existing.map { $0.key.utf8.count + $0.value.utf8.count } ?? 0
        return current - replaced + key.utf8.count + value.utf8.count <= maximumPayloadBytesPerScope
    }

    private let entriesByScope = LockedBox<[MemoryScope: [String: MemoryEntry]]>([:])

    public init(entries: [MemoryEntry] = []) {
        for entry in entries where !entry.dataSensitivity.blocksAutomaticExternalDelegation {
            // Seed import remains nonthrowing; inadmissible entries are skipped,
            // without replacing previously admitted entries.
            entriesByScope.withValue { scopes in
                guard Self.fitsEntry(key: entry.key, value: entry.value),
                      Self.fitsScope(scopes[entry.scope] ?? [:], key: entry.key, value: entry.value) else { return }
                scopes[entry.scope, default: [:]][entry.key] = entry
            }
        }
    }

    @discardableResult
    public func save(
        key: String,
        value: String,
        scope: MemoryScope,
        dataSensitivity: DataSensitivityLevel
    ) throws -> MemoryEntry {
        guard !dataSensitivity.blocksAutomaticExternalDelegation else {
            throw MemoryStoreWriteError.restrictedSensitiveDataNotStorable
        }

        guard Self.fitsEntry(key: key, value: value) else {
            throw MemoryStoreWriteError.entryTooLarge
        }
        let result: Result<MemoryEntry, MemoryStoreWriteError> = entriesByScope.withValue { entriesByScope in
            guard Self.fitsScope(entriesByScope[scope] ?? [:], key: key, value: value) else {
                return .failure(.scopeCapacityExceeded)
            }
            let now = Date()
            let existingEntry = entriesByScope[scope]?[key]
            let entry = MemoryEntry(
                id: existingEntry?.id ?? UUID(),
                scope: scope,
                key: key,
                value: value,
                dataSensitivity: dataSensitivity,
                createdAt: existingEntry?.createdAt ?? now,
                updatedAt: now
            )
            entriesByScope[scope, default: [:]][key] = entry
            return .success(entry)
        }
        return try result.get()
    }

    public func entries(in scope: MemoryScope) -> [MemoryEntry] {
        entriesByScope.withValue { entriesByScope in
            entriesByScope[scope, default: [:]].values.sorted { lhs, rhs in
                lhs.key < rhs.key
            }
        }
    }

    public func delete(scope: MemoryScope) {
        entriesByScope.withValue { $0[scope] = nil }
    }
}
