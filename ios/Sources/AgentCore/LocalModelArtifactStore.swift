import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Offline, owner-selected artifact provisioning. The app-owned directory is
/// distinct from Model Lab. No URLSession, arbitrary manifests, model execution,
/// qualification or automatic replacement. Call off the main actor.
public struct LocalModelArtifactStore: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case unsafeDirectory, busy, alreadyPresent, missing, insufficientSpace
        case invalidSource, sizeMismatch, verificationFailed, digestUnavailable, publicationFailed
    }

    public static let requiredQwenBytes = PinnedMLXSnapshot.qwenFiles.reduce(Int64(0)) { $0 + $1.bytes }
    private let root: URL
    public init(root: URL = defaultRoot()) { self.root = root }
    public static func defaultRoot() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iGentic/LocalModels", isDirectory: true)
    }

    // Keep the original Qwen path compatible with existing installed models.
    // Research artifacts have distinct names and no runtime lookup API.
    func destination(for pin: LocalModelMigrationCatalog.Pin) -> URL {
        let prefix = pin == .qwen3 ? pin.rawValue : "research-" + pin.rawValue
        return root.appendingPathComponent(prefix + "-" + pin.descriptor.revision, isDirectory: true)
    }

    public func importQwen(from source: URL) throws -> PinnedMLXSnapshot.Receipt {
        try importPinnedModel(.qwen3, from: source)
    }

    /// Explicit owner-selected pinned artifacts only. Research storage is not
    /// runtime admission: no arbitrary manifest, provider or dispatch API.
    public func importPinnedModel(_ pin: LocalModelMigrationCatalog.Pin, from source: URL) throws -> PinnedMLXSnapshot.Receipt {
        try Task.checkCancellation()
        #if canImport(CryptoKit)
        return try importSnapshot(from: source, entries: pin.manifest.files, pin: pin,
                                  verify: pin.verifyExport(directory:))
        #else
        throw Failure.digestUnavailable
        #endif
    }

    public func verifyInstalledQwen() throws -> PinnedMLXSnapshot.Receipt {
        try verifyInstalledModel(.qwen3)
    }

    /// Byte integrity only. Does not grant runtime access or change routing.
    public func verifyInstalledModel(_ pin: LocalModelMigrationCatalog.Pin) throws -> PinnedMLXSnapshot.Receipt {
        try Task.checkCancellation()
        return try withLease {
            let target = destination(for: pin)
            guard try exists(target) else { throw Failure.missing }
            try Task.checkCancellation()
            let verification = pin.verifyExport(directory: target)
            try Task.checkCancellation()
            return try verification.get()
        }
    }

    public enum InventoryStatus: String, Codable, Sendable {
        case missing, verifiedBytes, rejected, verificationUnavailable
    }

    public struct InventoryEntry: Equatable, Codable, Sendable {
        public let model: LocalModelMigrationCatalog.Descriptor
        public let status: InventoryStatus
    }

    /// Explicit, potentially expensive audit of known revision-bound paths.
    /// A single lease excludes cooperating imports and inference. Results are
    /// point-in-time byte checks, never runtime admission or deletion approval.
    public func inventory() throws -> [InventoryEntry] {
        try inventory(verify: { pin, directory in pin.verifyExport(directory: directory) })
    }

    // Internal fixture seam; callers outside AgentCore cannot supply a verifier.
    func inventory(verify: (LocalModelMigrationCatalog.Pin, URL) -> Result<PinnedMLXSnapshot.Receipt, PinnedMLXSnapshot.Rejection>) throws -> [InventoryEntry] {
        try Task.checkCancellation()
        return try withLease {
            var result: [InventoryEntry] = []
            for pin in LocalModelMigrationCatalog.Pin.allCases {
                try Task.checkCancellation()
                let model = pin.descriptor
                let target = destination(for: pin)
                var info = stat()
                let status: InventoryStatus
                if lstat(target.path, &info) != 0 {
                    guard errno == ENOENT else { throw Failure.unsafeDirectory }
                    status = .missing
                } else if info.st_mode & mode_t(S_IFMT) != mode_t(S_IFDIR) {
                    status = .rejected
                } else {
                    switch verify(pin, target) {
                    case .success(let receipt):
                        status = receipt.modelID == model.modelID && receipt.revision == model.revision
                            && receipt.fileCount == model.fileCount && receipt.totalBytes == model.totalBytes
                            ? .verifiedBytes : .rejected
                    case .failure(.cancelled): throw CancellationError()
                    case .failure(.digestUnavailable): status = .verificationUnavailable
                    case .failure: status = .rejected
                    }
                }
                try Task.checkCancellation()
                result.append(.init(model: model, status: status))
            }
            return result
        }
    }

    /// Trusted in-process runtime only. Hold the same cooperative lease
    /// through verification, load and inference, including all awaits.
    /// A caller must finish all work before returning; do not retain the URL
    /// or launch unstructured inference that outlives the operation.
    public func withVerifiedQwenForInference<T: Sendable>(
        operation: @Sendable (URL, PinnedMLXSnapshot.Receipt) async throws -> T
    ) async throws -> T {
        try await withAsyncLease {
            let destination = destination(for: .qwen3)
            guard try exists(destination) else { throw Failure.missing }
            let verification = PinnedMLXSnapshot.verifyQwen3(directory: destination)
            try Task.checkCancellation()
            let receipt = try verification.get()
            return try await operation(destination, receipt)
        }
    }

    func withAsyncLease<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        let fd = try acquireLease()
        defer { _ = close(fd) }
        try Task.checkCancellation()
        let result = try await operation()
        try Task.checkCancellation()
        return result
    }

    /// Internal fixture seam. Production supplies only the compiled pin and
    /// its existing SHA256 verifier. Caller controls the private root; no
    /// protection against a hostile ancestor or unrelated process writing it.
    func importSnapshot(from source: URL, entries: [PinnedMLXSnapshot.Entry],
                        pin: LocalModelMigrationCatalog.Pin = .qwen3,
                        verify: (URL) -> Result<PinnedMLXSnapshot.Receipt, PinnedMLXSnapshot.Rejection>) throws -> PinnedMLXSnapshot.Receipt {
        try Task.checkCancellation()
        return try withLease {
            try Task.checkCancellation()
            let destination = destination(for: pin)
            guard !(try exists(destination)) else { throw Failure.alreadyPresent }
            guard (1...32).contains(entries.count),
                  Set(entries.map(\.name)).count == entries.count,
                  entries.allSatisfy({ (1...4_000_000_000).contains($0.bytes) && !$0.name.isEmpty && $0.name != "." && $0.name != ".." && !$0.name.contains("/") && !$0.name.contains("\0") }) else { throw Failure.invalidSource }
            let total = entries.reduce(Int64(0)) { $0 + $1.bytes }
            guard total <= 4_000_000_000 else { throw Failure.invalidSource }
            let fs = try FileManager.default.attributesOfFileSystem(forPath: root.path)
            let required = try LocalModelImportCapacity.requiredBytes(forArtifactBytes: total)
            guard let free = fs[.systemFreeSize] as? NSNumber, free.int64Value >= required else { throw Failure.insufficientSpace }
            guard source.isFileURL else { throw Failure.invalidSource }
            let sourceFD = open(source.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard sourceFD >= 0 else { throw Failure.invalidSource }
            defer { _ = close(sourceFD) }
            let stage = root.appendingPathComponent(".import-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: stage) }
            for entry in entries {
                try Task.checkCancellation()
                try copy(entry: entry, sourceFD: sourceFD, to: stage.appendingPathComponent(entry.name))
            }
            let receipt: PinnedMLXSnapshot.Receipt
            let verification = verify(stage)
            try Task.checkCancellation()
            switch verification {
            case .success(let value): receipt = value
            case .failure(.cancelled): throw CancellationError()
            case .failure(.digestUnavailable): throw Failure.digestUnavailable
            case .failure: throw Failure.verificationFailed
            }
            guard receipt.modelID == pin.descriptor.modelID,
                  receipt.revision == pin.descriptor.revision,
                  receipt.fileCount == entries.count, receipt.totalBytes == total else { throw Failure.verificationFailed }
            try Task.checkCancellation()
            guard !(try exists(destination)) else { throw Failure.alreadyPresent }
            guard rename(stage.path, destination.path) == 0 else { throw Failure.publicationFailed }
            // No throwing operation after publication. No power-loss durability claim.
            return receipt
        }
    }

    private func exists(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        if errno == ENOENT { return false }
        throw Failure.unsafeDirectory
    }

    private func withLease<T>(_ body: () throws -> T) throws -> T {
        let fd = try acquireLease()
        defer { _ = close(fd) }
        return try body()
    }

    private func acquireLease() throws -> Int32 {
        guard root.isFileURL else { throw Failure.unsafeDirectory }
        if !(try exists(root)) {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        var info = stat()
        guard lstat(root.path, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else { throw Failure.unsafeDirectory }
        #if os(iOS)
        var protectedRoot = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try protectedRoot.setResourceValues(values)
        #endif
        let fd = open(root.appendingPathComponent(".model-import.lock").path,
                      O_CREAT | O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.busy }
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              info.st_uid == geteuid(), info.st_nlink == 1, info.st_mode & 0o077 == 0,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else { _ = close(fd); throw Failure.busy }
        return fd
    }

    private func copy(entry: PinnedMLXSnapshot.Entry, sourceFD: Int32, to url: URL) throws {
        let fd = openat(sourceFD, entry.name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw Failure.invalidSource }
        defer { _ = close(fd) }
        var before = stat()
        guard fstat(fd, &before) == 0, before.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              before.st_nlink == 1 else { throw Failure.invalidSource }
        guard Int64(before.st_size) == entry.bytes else { throw Failure.sizeMismatch }
        let output = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard output >= 0 else { throw Failure.publicationFailed }
        let writer = FileHandle(fileDescriptor: output, closeOnDealloc: true)
        defer { try? writer.close() }
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        #endif
        let reader = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        var remaining = entry.bytes
        while remaining > 0 {
            try Task.checkCancellation()
            let data = try reader.read(upToCount: Int(min(remaining, 1_048_576))) ?? Data()
            guard !data.isEmpty, Int64(data.count) <= remaining else { throw Failure.sizeMismatch }
            try writer.write(contentsOf: data)
            remaining -= Int64(data.count)
        }
        guard (try reader.read(upToCount: 1) ?? Data()).isEmpty else { throw Failure.sizeMismatch }
        var after = stat()
        guard fstat(fd, &after) == 0, after.st_nlink == 1, after.st_size == before.st_size else { throw Failure.sizeMismatch }
        try writer.close()
    }
}
