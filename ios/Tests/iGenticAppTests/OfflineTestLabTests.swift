import Foundation
import XCTest
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import iGenticApp

final class OfflineTestLabTests: XCTestCase {
    @MainActor
    func testNativeSuiteAndPortableMetadata() async throws {
        let report = try await OfflineTestLab.run()
        XCTAssertTrue(report.valid)
        XCTAssertEqual(report.measurements.dropLast().map(\.outcome), Array(repeating: .passed, count: 5))
        #if !os(iOS)
        XCTAssertEqual(report.measurements.last?.outcome, .unavailable)
        #endif
        let json = String(decoding: try OfflineTestHistory.encode([report]), as: UTF8.self)
        for forbidden in ["Notiz", "Akku", "localReport", "statusAvailable", "deviceName"] {
            XCTAssertFalse(json.contains(forbidden))
        }
    }

    @MainActor
    func testHistoryReopensAndRetainsLastTen() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("history.json")
        let store = OfflineTestHistory(url: url)
        XCTAssertTrue(try store.load().isEmpty)
        var last: UUID?
        for _ in 0..<11 {
            let report = try await OfflineTestLab.run()
            last = report.run
            _ = try store.append(report)
        }
        let reopened = try OfflineTestHistory(url: url).load()
        XCTAssertEqual(reopened.count, 10)
        XCTAssertEqual(reopened.first?.run, last)
        XCTAssertThrowsError(try store.append(reopened[0]))
    }

    @MainActor
    func testInvalidHistoryIsNotOverwritten() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let url = root.appendingPathComponent("history.json")
        let original = Data("invalid".utf8)
        try original.write(to: url)
        let report = try await OfflineTestLab.run()
        XCTAssertThrowsError(try OfflineTestHistory(url: url).append(report))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }
}

extension OfflineTestLabTests {
    @MainActor
    func testUnsafeHistoryEntriesAreRejectedWithoutReadingOrReplacing() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let url = root.appendingPathComponent("history.json")
        let outside = root.appendingPathComponent("outside.json")
        let report = try await OfflineTestLab.run()
        let original = try OfflineTestHistory.encode([report])
        try original.write(to: outside)
        let store = OfflineTestHistory(url: url)
        for kind in 0..<4 {
            switch kind {
            case 0: try FileManager.default.createSymbolicLink(at: url, withDestinationURL: outside)
            case 1: try FileManager.default.linkItem(at: outside, to: url)
            case 2: XCTAssertEqual(mkfifo(url.path, 0o600), 0)
            default: try Data(repeating: 65, count: 65_537).write(to: url)
            }
            XCTAssertThrowsError(try store.load())
            XCTAssertThrowsError(try store.append(report))
            try FileManager.default.removeItem(at: url)
            XCTAssertEqual(try Data(contentsOf: outside), original)
        }
        XCTAssertTrue(try store.load().isEmpty)
    }
}
