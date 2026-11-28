import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Advisory read-only capacity check for a resident model import. No directory
/// creation, reservation, model access, download or change of protection.
public enum LocalModelImportCapacity {
    public static let reserveBytes: Int64 = 64 * 1024 * 1024
    public enum Failure: Error, Equatable, Sendable { case invalidRequirement, unsafeDirectory, unavailable }
    public struct Reading: Equatable, Sendable {
        public let availableBytes: Int64
        public let requiredBytes: Int64
        public var sufficient: Bool { availableBytes >= requiredBytes }
    }

    public static func requiredBytes(forArtifactBytes bytes: Int64) throws -> Int64 {
        guard (1...4_000_000_000).contains(bytes) else { throw Failure.invalidRequirement }
        return bytes + reserveBytes
    }

    /// Use the nearest existing directory so preflight also works before the
    /// private model root has ever been created. The import must check again
    /// on the actual root while holding its lease. This is not a reservation.
    public static func read(at root: URL, artifactBytes: Int64) throws -> Reading {
        let required = try requiredBytes(forArtifactBytes: artifactBytes)
        guard root.isFileURL, root.path.hasPrefix("/") else { throw Failure.unsafeDirectory }
        var directory = root
        // Bound lookup and reject an existing non-directory or final symlink.
        for _ in 0..<32 {
            var info = stat()
            if lstat(directory.path, &info) == 0 {
                guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) else { throw Failure.unsafeDirectory }
                let fs = try FileManager.default.attributesOfFileSystem(forPath: directory.path)
                guard let free = fs[.systemFreeSize] as? NSNumber, free.int64Value >= 0 else { throw Failure.unavailable }
                return .init(availableBytes: free.int64Value, requiredBytes: required)
            }
            guard errno == ENOENT else { throw Failure.unsafeDirectory }
            let parent = directory.deletingLastPathComponent()
            guard parent.path != directory.path else { throw Failure.unavailable }
            directory = parent
        }
        throw Failure.unavailable
    }
}
