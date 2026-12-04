import XCTest
@testable import AgentCore

final class MemoryStoreTests: XCTestCase {
    func testSaveCreatesNewEntryWithMatchingCreatedAtAndUpdatedAt() throws {
        let store = MemoryStore()

        let entry = try store.save(
            key: "remember-me",
            value: "alpha",
            scope: .session,
            dataSensitivity: .lowRiskAppData
        )

        XCTAssertEqual(entry.scope, .session)
        XCTAssertEqual(entry.key, "remember-me")
        XCTAssertEqual(entry.value, "alpha")
        XCTAssertEqual(entry.dataSensitivity, .lowRiskAppData)
        XCTAssertEqual(entry.createdAt, entry.updatedAt)
    }

    func testSaveAcceptsEveryAllowedSensitivityLevel() throws {
        let store = MemoryStore()
        let allowedLevels: [DataSensitivityLevel] = [
            .publicData,
            .lowRiskAppData,
            .contextualPrivateData,
            .highlyPrivateData
        ]

        for (index, level) in allowedLevels.enumerated() {
            let entry = try store.save(
                key: "allowed-\(index)",
                value: "value-\(index)",
                scope: .session,
                dataSensitivity: level
            )
            XCTAssertEqual(entry.dataSensitivity, level)
        }

        XCTAssertEqual(store.entries(in: .session).count, allowedLevels.count)
    }

    func testRestrictedSensitiveDataIsRejectedBeforeStoreMutation() throws {
        let store = MemoryStore()
        _ = try store.save(
            key: "existing",
            value: "safe",
            scope: .session,
            dataSensitivity: .contextualPrivateData
        )

        XCTAssertThrowsError(
            try store.save(
                key: "restricted",
                value: "must-not-persist",
                scope: .session,
                dataSensitivity: .restrictedSensitiveData
            )
        ) { error in
            XCTAssertEqual(error as? MemoryStoreWriteError, .restrictedSensitiveDataNotStorable)
        }

        XCTAssertEqual(store.entries(in: .session).map(\.key), ["existing"])
    }

    func testRestrictedSensitiveDataCannotOverwriteExistingEntry() throws {
        let store = MemoryStore()
        let original = try store.save(
            key: "protected",
            value: "safe",
            scope: .session,
            dataSensitivity: .lowRiskAppData
        )

        XCTAssertThrowsError(
            try store.save(
                key: "protected",
                value: "restricted",
                scope: .session,
                dataSensitivity: .restrictedSensitiveData
            )
        )

        XCTAssertEqual(store.entries(in: .session), [original])
    }

    func testSavingSameKeyInSameScopePreservesIdentityAndUpdatesValueAndSensitivity() throws {
        let store = MemoryStore()

        let original = try store.save(
            key: "theme",
            value: "light",
            scope: .session,
            dataSensitivity: .lowRiskAppData
        )
        let updated = try store.save(
            key: "theme",
            value: "dark",
            scope: .session,
            dataSensitivity: .contextualPrivateData
        )

        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.createdAt, original.createdAt)
        XCTAssertEqual(updated.value, "dark")
        XCTAssertEqual(updated.dataSensitivity, .contextualPrivateData)
        XCTAssertGreaterThanOrEqual(updated.updatedAt, original.updatedAt)
    }

    func testEntriesInScopeReturnsOnlyRequestedScopeSortedByKey() throws {
        let store = MemoryStore()
        _ = try store.save(key: "zeta", value: "3", scope: .session, dataSensitivity: .publicData)
        _ = try store.save(key: "alpha", value: "1", scope: .session, dataSensitivity: .lowRiskAppData)
        _ = try store.save(key: "beta", value: "2", scope: .session, dataSensitivity: .contextualPrivateData)
        _ = try store.save(key: "task-only", value: "x", scope: .task, dataSensitivity: .highlyPrivateData)

        let entries = store.entries(in: .session)

        XCTAssertEqual(entries.map(\.key), ["alpha", "beta", "zeta"])
        XCTAssertTrue(entries.allSatisfy { $0.scope == .session })
    }

    func testSessionAndTaskScopesAreIsolatedForSameKey() throws {
        let store = MemoryStore()

        let sessionEntry = try store.save(
            key: "shared",
            value: "session",
            scope: .session,
            dataSensitivity: .lowRiskAppData
        )
        let taskEntry = try store.save(
            key: "shared",
            value: "task",
            scope: .task,
            dataSensitivity: .contextualPrivateData
        )

        XCTAssertEqual(store.entries(in: .session), [sessionEntry])
        XCTAssertEqual(store.entries(in: .task), [taskEntry])
        XCTAssertNotEqual(sessionEntry.id, taskEntry.id)
        XCTAssertNotEqual(sessionEntry.scope, taskEntry.scope)
    }

    func testDeleteScopeClearsOnlyTargetedScopeAndLeavesOthersIntact() throws {
        let store = MemoryStore()
        let sessionEntry = try store.save(
            key: "session-key",
            value: "a",
            scope: .session,
            dataSensitivity: .lowRiskAppData
        )
        let taskEntry = try store.save(
            key: "task-key",
            value: "b",
            scope: .task,
            dataSensitivity: .contextualPrivateData
        )

        store.delete(scope: .session)

        XCTAssertTrue(store.entries(in: .session).isEmpty)
        XCTAssertEqual(store.entries(in: .task), [taskEntry])
        XCTAssertEqual(taskEntry.key, "task-key")
        XCTAssertEqual(sessionEntry.scope, .session)
    }

    func testInitWithEntriesSeedsEntriesByScope() {
        let createdAt = Date(timeIntervalSince1970: 100)
        let updatedAt = Date(timeIntervalSince1970: 200)
        let sessionEntry = MemoryEntry(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            scope: .session,
            key: "session-key",
            value: "session-value",
            dataSensitivity: .lowRiskAppData,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
        let taskEntry = MemoryEntry(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            scope: .task,
            key: "task-key",
            value: "task-value",
            dataSensitivity: .contextualPrivateData,
            createdAt: createdAt,
            updatedAt: updatedAt
        )

        let store = MemoryStore(entries: [taskEntry, sessionEntry])

        XCTAssertEqual(store.entries(in: .session), [sessionEntry])
        XCTAssertEqual(store.entries(in: .task), [taskEntry])
    }
}


extension MemoryStoreTests {
    func testUTF8LimitRejectsOversizedOverwriteWithoutMutation() throws {
        let store = MemoryStore()
        let original = try store.save(key: "key", value: "safe", scope: .task, dataSensitivity: .publicData)
        for (key, value) in [("key", String(repeating: "ä", count: 4097)), (String(repeating: "ä", count: 65), "x")] {
            XCTAssertThrowsError(try store.save(key: key, value: value, scope: .task, dataSensitivity: .publicData)) {
                XCTAssertEqual($0 as? MemoryStoreWriteError, .entryTooLarge)
            }
        }
        XCTAssertEqual(store.entries(in: .task), [original])
    }

    func testEntryLimitAllowsReplacementAndSeparateScope() throws {
        let store = MemoryStore()
        for i in 0..<MemoryStore.maximumEntriesPerScope {
            try store.save(key: "k\(i)", value: "x", scope: .task, dataSensitivity: .publicData)
        }
        XCTAssertThrowsError(try store.save(key: "extra", value: "x", scope: .task, dataSensitivity: .publicData)) {
            XCTAssertEqual($0 as? MemoryStoreWriteError, .scopeCapacityExceeded)
        }
        let before = try XCTUnwrap(store.entries(in: .task).first { $0.key == "k0" })
        let after = try store.save(key: "k0", value: "replacement", scope: .task, dataSensitivity: .publicData)
        XCTAssertEqual(before.id, after.id)
        try store.save(key: "extra", value: "x", scope: .session, dataSensitivity: .publicData)
        store.delete(scope: .task)
        XCTAssertEqual(store.entries(in: .task).count, 0)
        XCTAssertEqual(store.entries(in: .session).count, 1)
    }

    func testPayloadLimitAndSeedAdmission() throws {
        let full = String(repeating: "x", count: MemoryStore.maximumValueBytes)
        let store = MemoryStore(entries: (0..<32).map { MemoryEntry(scope: .session, key: "k\($0)", value: full, dataSensitivity: .publicData) })
        XCTAssertEqual(store.entries(in: .session).count, 15)
        let old = try XCTUnwrap(store.entries(in: .session).first { $0.key == "k0" })
        try store.save(key: "small", value: String(repeating: "x", count: 8100), scope: .session, dataSensitivity: .publicData)
        XCTAssertThrowsError(try store.save(key: "extra", value: full, scope: .session, dataSensitivity: .publicData)) {
            XCTAssertEqual($0 as? MemoryStoreWriteError, .scopeCapacityExceeded)
        }
        XCTAssertEqual(store.entries(in: .session).first { $0.key == "k0" }, old)
        try store.save(key: "k0", value: "small", scope: .session, dataSensitivity: .publicData)
        try store.save(key: "new", value: full, scope: .session, dataSensitivity: .publicData)
        XCTAssertEqual(store.entries(in: .session).count, 17)
    }
}
