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

    private var destination: URL { root.appendingPathComponent("qwen3-0.6b-" + PinnedMLXSnapshot.revision, isDirectory: true) }

    /// Only the reviewed Qwen pin can be imported in this first slice. Exact
    /// bytes are verified after copying, not trusted from the source folder.
    public func importQwen(from source: URL) throws -> PinnedMLXSnapshot.Receipt {
        try Task.checkCancellation()
        #if canImport(CryptoKit)
        return try importSnapshot(from: source, entries: PinnedMLXSnapshot.qwenFiles,
                           verify: PinnedMLXSnapshot.verifyQwen3)
        #else
        throw Failure.digestUnavailable
        #endif
    }

    /// Rehash rather than trusting a cached 'installed' flag. This is a byte
    /// receipt only; a future runtime needs its own exclusive load lease.
    public func verifyInstalledQwen() throws -> PinnedMLXSnapshot.Receipt {
        try Task.checkCancellation()
        return try withLease {
            guard try exists(destination) else { throw Failure.missing }
            try Task.checkCancellation()
            let verification = PinnedMLXSnapshot.verifyQwen3(directory: destination)
            try Task.checkCancellation()
            let receipt = try verification.get()
            return receipt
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
                        verify: (URL) -> Result<PinnedMLXSnapshot.Receipt, PinnedMLXSnapshot.Rejection>) throws -> PinnedMLXSnapshot.Receipt {
        try Task.checkCancellation()
        return try withLease {
            try Task.checkCancellation()
            guard !(try exists(destination)) else { throw Failure.alreadyPresent }
            let total = entries.reduce(Int64(0)) { $0 + $1.bytes }
            guard (1...32).contains(entries.count), total > 0, total <= 4_000_000_000,
                  Set(entries.map(\.name)).count == entries.count,
                  entries.allSatisfy({ $0.bytes > 0 && !$0.name.isEmpty && $0.name != "." && $0.name != ".." && !$0.name.contains("/") && !$0.name.contains("\0") }) else { throw Failure.invalidSource }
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
            guard receipt.modelID == PinnedMLXSnapshot.modelID,
                  receipt.revision == PinnedMLXSnapshot.revision,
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
