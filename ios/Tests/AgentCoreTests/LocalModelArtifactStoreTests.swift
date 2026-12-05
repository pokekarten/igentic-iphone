import Foundation
import XCTest
@testable import AgentCore

final class LocalModelArtifactStoreTests: XCTestCase {
    private let entries: [PinnedMLXSnapshot.Entry] = [.init(name: "fixture.json", bytes: 3, digest: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")]
    private func fixture(_ body: (URL, URL, LocalModelArtifactStore) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("source")
        let root = dir.appendingPathComponent("models")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: source.appendingPathComponent("fixture.json"))
        try body(source, root, LocalModelArtifactStore(root: root))
    }
    private func receipt() -> PinnedMLXSnapshot.Receipt {
        .init(modelID: PinnedMLXSnapshot.modelID, revision: PinnedMLXSnapshot.revision, fileCount: 1, totalBytes: 3)
    }
    private func verify(_ directory: URL) -> Result<PinnedMLXSnapshot.Receipt, PinnedMLXSnapshot.Rejection> {
        guard (try? Data(contentsOf: directory.appendingPathComponent("fixture.json"))) == Data("abc".utf8) else { return .failure(.digestMismatch) }
        return .success(receipt())
    }
    private func installed(_ root: URL) -> URL { root.appendingPathComponent("qwen3-0.6b-" + PinnedMLXSnapshot.revision) }
    private func assertNoStage(_ root: URL) throws {
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".import-") }, [])
    }
    func testImportCopiesOnlyPinnedFilesAndNeverReplaces() throws {
        try fixture { source, root, store in
            try Data("ignored".utf8).write(to: source.appendingPathComponent("extra"))
            XCTAssertEqual(try store.importSnapshot(from: source, entries: entries, verify: verify), receipt())
            let target = installed(root).appendingPathComponent("fixture.json")
            XCTAssertEqual(try Data(contentsOf: target), Data("abc".utf8))
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: installed(root).path), ["fixture.json"])
            XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
            try Data("bad".utf8).write(to: source.appendingPathComponent("fixture.json"))
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify)) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .alreadyPresent) }
            XCTAssertEqual(try Data(contentsOf: target), Data("abc".utf8))
            try assertNoStage(root)
        }
    }
    func testBadDigestAndWrongReceiptNeverPublish() throws {
        try fixture { source, root, store in
            try Data("bad".utf8).write(to: source.appendingPathComponent("fixture.json"))
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify)) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .verificationFailed) }
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: { _ in .success(.init(modelID: "wrong", revision: PinnedMLXSnapshot.revision, fileCount: 1, totalBytes: 3)) }))
            XCTAssertFalse(FileManager.default.fileExists(atPath: installed(root).path))
            try assertNoStage(root)
        }
    }
    func testRejectsOversizeAndMissingFilesBeforeVerification() throws {
        try fixture { source, root, store in
            let file = source.appendingPathComponent("fixture.json")
            try Data("toolarge".utf8).write(to: file)
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: { _ in XCTFail("verification must not run"); return .failure(.invalidFile) }))
            try FileManager.default.removeItem(at: file)
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify))
            XCTAssertFalse(FileManager.default.fileExists(atPath: installed(root).path))
            try assertNoStage(root)
        }
    }
    func testRejectsSymlinkHardlinkAndFIFOWithoutBlocking() throws {
        try fixture { source, root, store in
            let file = source.appendingPathComponent("fixture.json")
            let outside = source.appendingPathComponent("other")
            try Data("abc".utf8).write(to: outside)
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: outside)
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify))
            try FileManager.default.removeItem(at: file)
            try FileManager.default.linkItem(at: outside, to: file)
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify))
            try FileManager.default.removeItem(at: file)
            XCTAssertEqual(mkfifo(file.path, 0o600), 0)
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify))
            try assertNoStage(root)
        }
    }
    func testUnsafeRootAndExistingDestinationAreNotTouched() throws {
        try fixture { source, root, store in
            try FileManager.default.createSymbolicLink(at: root, withDestinationURL: source)
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify)) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .unsafeDirectory) }
            try FileManager.default.removeItem(at: root)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try FileManager.default.createSymbolicLink(at: installed(root), withDestinationURL: source)
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify)) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .alreadyPresent) }
            XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent("fixture.json")), Data("abc".utf8))
        }
    }
    func testBusyLeaseAndPinnedPublicAPI() throws {
        try fixture { source, root, store in
            XCTAssertEqual(LocalModelArtifactStore.requiredQwenBytes, 351_383_618)
            XCTAssertThrowsError(try store.verifyInstalledQwen()) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .missing) }
            let lock = open(root.appendingPathComponent(".model-import.lock").path, O_RDWR)
            XCTAssertGreaterThanOrEqual(lock, 0)
            guard lock >= 0 else { return }
            defer { _ = close(lock) }
            XCTAssertEqual(flock(lock, LOCK_EX | LOCK_NB), 0)
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: verify)) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .busy) }
            #if !canImport(CryptoKit)
            XCTAssertThrowsError(try store.importQwen(from: source)) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .digestUnavailable) }
            #endif
        }
    }
    #if canImport(CryptoKit)
    func testRealDigestVerifierOnSyntheticSnapshot() throws {
        try fixture { source, root, store in
            let receipt = try store.importSnapshot(from: source, entries: entries, verify: { stage in
                PinnedMLXSnapshot.verify(directory: stage, entries: self.entries).map { bytes in
                    .init(modelID: PinnedMLXSnapshot.modelID, revision: PinnedMLXSnapshot.revision, fileCount: self.entries.count, totalBytes: bytes)
                }
            })
            XCTAssertEqual(receipt, self.receipt())
            XCTAssertEqual(try Data(contentsOf: installed(root).appendingPathComponent("fixture.json")), Data("abc".utf8))
        }
    }
    #endif

}

extension LocalModelArtifactStoreTests {
    @MainActor
    func testInferenceLeaseSurvivesAwaitAndReleasesOnFailure() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LocalModelArtifactStore(root: dir)
        do {
            let _: Bool = try await store.withAsyncLease {
                await Task.yield()
                XCTAssertThrowsError(try store.verifyInstalledQwen()) {
                    XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .busy)
                }
                throw LocalModelArtifactStore.Failure.verificationFailed
            }
            XCTFail("expected failure")
        } catch { XCTAssertEqual(error as? LocalModelArtifactStore.Failure, .verificationFailed) }
        XCTAssertThrowsError(try store.verifyInstalledQwen()) {
            XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .missing)
        }
        let completed = try await store.withAsyncLease { true }
        XCTAssertTrue(completed)
    }

    @MainActor
    func testMissingArtifactNeverInvokesRuntime() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LocalModelArtifactStore(root: dir)
        do {
            _ = try await store.withVerifiedQwenForInference { _, _ in
                XCTFail("missing artifact must not reach runtime")
                return true
            }
            XCTFail("expected missing")
        } catch { XCTAssertEqual(error as? LocalModelArtifactStore.Failure, .missing) }
        XCTAssertThrowsError(try store.verifyInstalledQwen()) {
            XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .missing)
        }
    }
}

extension LocalModelArtifactStoreTests {
    func testCancelledDigestNeverPublishesAndReleasesLease() throws {
        try fixture { source, root, store in
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, verify: { _ in .failure(.cancelled) })) {
                XCTAssertTrue($0 is CancellationError)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: installed(root).path))
            try assertNoStage(root)
            XCTAssertEqual(try store.importSnapshot(from: source, entries: entries, verify: verify), receipt())
        }
    }

    @MainActor
    func testCancelledVerificationDoesNotCreateRoot() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalModelArtifactStore(root: root)
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try store.verifyInstalledQwen(); return false }
            catch { return error is CancellationError }
        }.value
        XCTAssertTrue(cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
}

extension LocalModelArtifactStoreTests {
    private func fixtureReceipt(_ pin: LocalModelMigrationCatalog.Pin) -> PinnedMLXSnapshot.Receipt {
        .init(modelID: pin.descriptor.modelID, revision: pin.descriptor.revision, fileCount: 1, totalBytes: 3)
    }

    func testAllPinsHaveDistinctRevisionBoundStorageAndValidCapacity() throws {
        try fixture { _, root, store in
            let pins = LocalModelMigrationCatalog.Pin.allCases
            let paths = pins.map { store.destination(for: $0) }
            XCTAssertEqual(Set(paths).count, 11)
            XCTAssertEqual(store.destination(for: .qwen3).path, installed(root).path)
            for pin in pins {
                XCTAssertEqual(store.destination(for: pin).deletingLastPathComponent().path, root.path)
                XCTAssertTrue(store.destination(for: pin).lastPathComponent.hasSuffix(pin.descriptor.revision))
                XCTAssertEqual(store.destination(for: pin).lastPathComponent.hasPrefix("research-"), pin != .qwen3)
                XCTAssertNoThrow(try LocalModelImportCapacity.requiredBytes(forArtifactBytes: pin.descriptor.totalBytes))
            }
        }
    }

    func testDifferentResearchPinsCoexistAndNeverReplaceQwen() throws {
        try fixture { source, root, store in
            let pins: [LocalModelMigrationCatalog.Pin] = [.qwen3, .qwen35FourB, .qwen3TextFourB]
            for pin in pins {
                XCTAssertEqual(try store.importSnapshot(from: source, entries: entries, pin: pin,
                    verify: { _ in .success(self.fixtureReceipt(pin)) }), fixtureReceipt(pin))
            }
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, pin: .qwen35FourB,
                verify: { _ in XCTFail("must not verify replacement"); return .failure(.invalidFile) })) {
                XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .alreadyPresent)
            }
            for pin in pins {
                XCTAssertEqual(try Data(contentsOf: store.destination(for: pin).appendingPathComponent("fixture.json")), Data("abc".utf8))
            }
            try assertNoStage(root)
        }
    }

    func testResearchWrongRevisionOrWrongModelNeverPublishes() throws {
        try fixture { source, root, store in
            let pin = LocalModelMigrationCatalog.Pin.qwen35FourB
            let wrong: [PinnedMLXSnapshot.Receipt] = [fixtureReceipt(.qwen3TextFourB),
                .init(modelID: pin.descriptor.modelID, revision: "wrong", fileCount: 1, totalBytes: 3)]
            for receipt in wrong {
                XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, pin: pin,
                    verify: { _ in .success(receipt) })) {
                    XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .verificationFailed)
                }
                XCTAssertFalse(FileManager.default.fileExists(atPath: store.destination(for: pin).path))
                try assertNoStage(root)
            }
        }
    }

    func testResearchCancellationAndOversizedManifestNeverPublish() throws {
        try fixture { source, root, store in
            let pin = LocalModelMigrationCatalog.Pin.lfm350
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: entries, pin: pin,
                verify: { _ in .failure(.cancelled) })) { XCTAssertTrue($0 is CancellationError) }
            let oversized: [PinnedMLXSnapshot.Entry] = [.init(name: "a", bytes: Int64.max, digest: ""), .init(name: "b", bytes: Int64.max, digest: "")]
            XCTAssertThrowsError(try store.importSnapshot(from: source, entries: oversized, pin: pin,
                verify: { _ in XCTFail("must reject before verification"); return .failure(.invalidFile) })) {
                XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .invalidSource)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.destination(for: pin).path))
            try assertNoStage(root)
        }
    }

    @MainActor
    func testResearchArtifactCannotSatisfyQwenRuntimeAndSharesLease() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalModelArtifactStore(root: root)
        let pin = LocalModelMigrationCatalog.Pin.qwen35
        let source = root.appendingPathComponent("source")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        try Data("abc".utf8).write(to: source.appendingPathComponent("fixture.json"))
        _ = try store.importSnapshot(from: source, entries: entries, pin: pin, verify: { _ in .success(self.fixtureReceipt(pin)) })
        do {
            _ = try await store.withVerifiedQwenForInference { _, _ in XCTFail("research must not reach runtime"); return true }
            XCTFail("expected missing Qwen")
        } catch { XCTAssertEqual(error as? LocalModelArtifactStore.Failure, .missing) }
        _ = try await store.withAsyncLease {
            XCTAssertThrowsError(try store.verifyInstalledModel(pin)) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .busy) }
            return true
        }
        #if !canImport(CryptoKit)
        XCTAssertThrowsError(try store.importPinnedModel(pin, from: source)) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .digestUnavailable) }
        #endif
    }
}

extension LocalModelArtifactStoreTests {
    func testInventoryDistinguishesMissingRejectedAndUnavailable() throws {
        try fixture { source, root, store in
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try FileManager.default.createDirectory(at: store.destination(for: .qwen3), withIntermediateDirectories: false)
            try FileManager.default.createDirectory(at: store.destination(for: .qwen35), withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: store.destination(for: .lfm350), withDestinationURL: source)
            let entries = try store.inventory { pin, _ in
                XCTAssertNotEqual(pin, .lfm350, "symlink must not reach verifier")
                return .failure(pin == .qwen3 ? .digestUnavailable : .digestMismatch)
            }
            XCTAssertEqual(entries.count, LocalModelMigrationCatalog.Pin.allCases.count)
            let states = Dictionary(uniqueKeysWithValues: entries.map { ($0.model.key, $0.status) })
            XCTAssertEqual(states[.qwen3], .verificationUnavailable)
            XCTAssertEqual(states[.qwen35], .rejected)
            XCTAssertEqual(states[.lfm350], .rejected)
            XCTAssertEqual(states[.qwen2b], .missing)
            XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent("fixture.json")), Data("abc".utf8))
        }
    }

    func testInventoryMatchesReceiptWithoutGrantingResearchAdmission() throws {
        try fixture { _, root, store in
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            for pin in [LocalModelMigrationCatalog.Pin.qwen35, .qwen3] {
                try FileManager.default.createDirectory(at: store.destination(for: pin), withIntermediateDirectories: false)
            }
            let entries = try store.inventory { pin, _ in
                let d = pin.descriptor
                return .success(.init(modelID: d.modelID, revision: pin == .qwen3 ? "wrong" : d.revision,
                    fileCount: d.fileCount, totalBytes: d.totalBytes))
            }
            let research = try XCTUnwrap(entries.first { $0.model.key == .qwen35 })
            XCTAssertEqual(research.status, .verifiedBytes)
            XCTAssertEqual(research.model.scope, .researchOnly)
            XCTAssertEqual(entries.first { $0.model.key == .qwen3 }?.status, .rejected)
        }
    }

    func testInventoryCancellationReleasesLeaseAndReturnsNoPartialReport() throws {
        try fixture { _, root, store in
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try FileManager.default.createDirectory(at: store.destination(for: .qwen3), withIntermediateDirectories: false)
            XCTAssertThrowsError(try store.inventory { _, _ in .failure(.cancelled) }) { XCTAssertTrue($0 is CancellationError) }
            XCTAssertEqual(try store.inventory { _, _ in .failure(.digestMismatch) }.count, 11)
        }
    }

    func testInventoryRefusesConcurrentLease() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalModelArtifactStore(root: root)
        let completed = try await store.withAsyncLease {
            XCTAssertThrowsError(try store.inventory()) { XCTAssertEqual($0 as? LocalModelArtifactStore.Failure, .busy) }
            return true
        }
        XCTAssertTrue(completed)
        XCTAssertEqual(try store.inventory().filter { $0.status == .missing }.count, 11)
    }
}
