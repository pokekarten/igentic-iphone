import Foundation
import XCTest
@testable import AgentCore

final class LocalModelMigrationCatalogTests: XCTestCase {
    typealias Pin = LocalModelMigrationCatalog.Pin
    func testCatalogCoversElevenPinsWithoutPromotingResearch() {
        let catalog = LocalModelMigrationCatalog.descriptors
        XCTAssertEqual(catalog.count, 11)
        XCTAssertEqual(Set(catalog.map(\.modelID)).count, 11)
        XCTAssertEqual(Set(catalog.map(\.key)).count, 11)
        XCTAssertEqual(catalog.filter { $0.scope == .existingBoundedDiagnostic }.map(\.key), [.qwen3])
        XCTAssertTrue(catalog.allSatisfy { $0.fileCount > 0 && $0.totalBytes > 0 && $0.revision.count == 40 })
    }
    func testExactSizesAndSeparateFourBVariants() {
        let expected: [Pin: Int64] = [
            .qwen3: 351_383_618, .lfm350: 226_583_972, .qwen35: 652_039_365,
            .granite350: 201_810_115, .miniCPM5: 618_039_803, .falcon90: 53_968_563,
            .smol135: 79_221_815, .lfm12: 663_422_439, .qwen2b: 1_749_154_715,
            .qwen35FourB: 3_061_220_555, .qwen3TextFourB: 2_278_990_177,
        ]
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: LocalModelMigrationCatalog.descriptors.map { ($0.key, $0.totalBytes) }), expected)
        XCTAssertNotEqual(Pin.qwen35FourB.descriptor.revision, Pin.qwen3TextFourB.descriptor.revision)
        XCTAssertEqual(Pin.qwen3.descriptor.totalBytes, LocalModelArtifactStore.requiredQwenBytes)
    }
    func testRouterPinsAgreeWithMigrationCatalog() {
        let catalog = LocalModelMigrationCatalog.descriptors
        for model in OfflineModelRouter.Model.allCases where model != .apple {
            let pin = catalog.first { $0.modelID == model.identifier }
            XCTAssertEqual(pin?.revision, model.revision)
            XCTAssertEqual(pin?.fileCount, model.artifactMetadata?.fileCount)
            XCTAssertEqual(pin?.totalBytes, model.artifactMetadata?.totalBytes)
        }
    }
    func testEmptyAndUnrecognizedExportsNeverVerify() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertNil(Pin(rawValue: "../other"))
        for pin in Pin.allCases {
            #if canImport(CryptoKit)
            XCTAssertEqual(pin.verifyExport(directory: root), .failure(.unexpectedFiles))
            #else
            XCTAssertEqual(pin.verifyExport(directory: root), .failure(.digestUnavailable))
            #endif
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
    }
    @MainActor
    func testCancelledExportVerificationFailsBeforeAccess() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let result = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return Pin.qwen35FourB.verifyExport(directory: root)
        }.value
        XCTAssertEqual(result, .failure(.cancelled))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
}
