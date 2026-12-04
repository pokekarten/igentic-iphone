import Foundation
import XCTest
@testable import iGenticApp

final class LocalEvidenceTaskTests: XCTestCase {
    func testRealWorkspaceTaskProducesCitedEvidenceAndNoWrite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\n\nRaum Zeder"), confirmedByOwner: true)
        try store.apply(store.preview(name: "b", text: "Budget 17"), confirmedByOwner: true)
        let result = try LocalEvidenceTask.run(query: "budget zeder", mode: .allTerms, workspace: root)
        XCTAssertEqual(result.completed, [.authorize, .retrieve, .validate])
        XCTAssertEqual(result.includedLines, 2)
        XCTAssertTrue(result.report.hasSuffix("[a:1] Budget 42\n[a:3] Raum Zeder"))
        XCTAssertTrue(result.audit.contains { $0.type == .policyDecision })
        XCTAssertTrue(result.audit.contains { $0.type == .routeSelected })
        XCTAssertEqual(try store.listNames(), ["a", "b"])
        XCTAssertEqual(try store.read(name: "a"), "Budget 42\n\nRaum Zeder")
    }

    func testSensitiveQueryDeniedBeforeWorkspaceAccess() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: restricted, mode: .literal, workspace: root)) {
            XCTAssertEqual($0 as? LocalEvidenceTask.Failure, .policyDenied)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testNoEvidenceIsNotSuccessfulTask() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Zeder", mode: .literal, workspace: root)) {
            XCTAssertEqual($0 as? LocalEvidenceTask.Failure, .noEvidence)
        }
        XCTAssertEqual(try store.listNames(), ["a"])
    }

    func testMissingWorkspaceRemainsMissing() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Zeder", mode: .literal, workspace: root))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testRestrictedEvidenceIsNotReturned() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        try store.apply(store.preview(name: "a", text: "Konto " + restricted), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Konto", mode: .literal, workspace: root)) {
            XCTAssertEqual($0 as? LocalEvidenceTask.Failure, .policyDenied)
        }
        XCTAssertEqual(try store.listNames(), ["a"])
    }
    func testAdaptiveSearchBroadensOnlyZeroMatches() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\nRaum Zeder"), confirmedByOwner: true)
        let broad = try LocalEvidenceTask.run(query: "budget zeder", mode: .adaptive, workspace: root)
        XCTAssertEqual(broad.attemptedModes, [.literal, .allTerms])
        XCTAssertEqual(broad.includedLines, 2)
        let exact = try LocalEvidenceTask.run(query: "Budget 42", mode: .adaptive, workspace: root)
        XCTAssertEqual(exact.attemptedModes, [.literal])
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Absent", mode: .adaptive, workspace: root))
        XCTAssertEqual(try store.read(name: "a"), "Budget 42\nRaum Zeder")
    }

    func testAdaptiveDoesNotBroadenOmittedOrRestrictedEvidence() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget Zeder " + String(repeating: "x", count: 600)), confirmedByOwner: true)
        try store.apply(store.preview(name: "b", text: "Budget 42\nZeder"), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Budget Zeder", mode: .adaptive, workspace: root)) {
            XCTAssertEqual($0 as? LocalEvidenceTask.Failure, .noEvidence)
        }
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        try store.apply(store.preview(name: "c", text: "Konto " + restricted + "\nZeder"), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Konto Zeder", mode: .adaptive, workspace: root)) {
            XCTAssertEqual($0 as? LocalEvidenceTask.Failure, .policyDenied)
        }
    }
    func testRestrictedContentOutsideSelectedLinesCannotContributeEvidence() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        let source = "Budget 42\nKonto " + restricted
        try store.apply(store.preview(name: "a", text: source), confirmedByOwner: true)
        for mode: LocalEvidenceTask.Mode in [.literal, .allTerms, .adaptive] {
            XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Budget", mode: mode, workspace: root)) {
                XCTAssertEqual($0 as? LocalEvidenceTask.Failure, .policyDenied)
            }
        }
        try store.apply(store.preview(name: "b", text: "Raum Zeder"), confirmedByOwner: true)
        XCTAssertEqual(try LocalEvidenceTask.run(query: "Zeder", mode: .literal, workspace: root).includedLines, 1)
        XCTAssertEqual(try store.read(name: "a"), source)
    }
}
