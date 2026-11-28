import Foundation
import XCTest
@testable import AgentCore

final class LocalModelImportCapacityTests: XCTestCase {
    func testExactThresholdAndInvalidRequirements() throws {
        let bytes = try LocalModelImportCapacity.requiredBytes(forArtifactBytes: 351_383_618)
        XCTAssertEqual(bytes, 418_492_482)
        XCTAssertFalse(LocalModelImportCapacity.Reading(availableBytes: bytes - 1, requiredBytes: bytes).sufficient)
        XCTAssertTrue(LocalModelImportCapacity.Reading(availableBytes: bytes, requiredBytes: bytes).sufficient)
        for invalid: Int64 in [0, -1, 4_000_000_001, Int64.max] {
            XCTAssertThrowsError(try LocalModelImportCapacity.requiredBytes(forArtifactBytes: invalid))
        }
    }

    func testReadOnlyMissingRootUsesExistingAncestor() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let target = root.appendingPathComponent("iGentic/LocalModels")
        let report = try LocalModelImportCapacity.read(at: target, artifactBytes: 351_383_618)
        XCTAssertEqual(report.requiredBytes, 418_492_482)
        XCTAssertGreaterThanOrEqual(report.availableBytes, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
    }

    func testExistingFileAndSymlinkAreRejected() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let file = root.appendingPathComponent("file")
        let link = root.appendingPathComponent("link")
        let original = Data("fixture".utf8)
        try original.write(to: file)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        for target in [file, link] {
            XCTAssertThrowsError(try LocalModelImportCapacity.read(at: target, artifactBytes: 1))
        }
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testNonFileURLRejected() throws {
        XCTAssertThrowsError(try LocalModelImportCapacity.read(at: URL(string: "https://example.invalid/model")!, artifactBytes: 1))
    }
}
