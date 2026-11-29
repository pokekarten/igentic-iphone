import Foundation
import XCTest
@testable import iGenticApp

final class LocalSavedEvidenceVerificationTests: XCTestCase {
    func testReopenedReportAfterSourceChanges() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\n\nRaum Zeder"), confirmedByOwner: true)
        let results = try ["Budget", "Raum"].map { try LocalEvidenceTask.run(query: $0, mode: .literal, workspace: root) }
        let preview = try LocalEvidenceReport.preview(results, name: "bericht", store: store)
        try LocalEvidenceReport.save(preview, store: store, confirmedByOwner: true)
        XCTAssertEqual(try LocalEvidenceVerification.verifySaved(name: "bericht", workspace: root), .init(checked: 2, unchanged: 2))
        try store.apply(store.preview(name: "a", text: "Budget 99\n\nRaum Zeder"), confirmedByOwner: true)
        XCTAssertEqual(try LocalEvidenceVerification.verifySaved(name: "bericht", workspace: root), .init(checked: 2, unchanged: 1))
        try FileManager.default.removeItem(at: root.appendingPathComponent("a.txt"))
        XCTAssertEqual(try LocalEvidenceVerification.verifySaved(name: "bericht", workspace: root), .init(checked: 2, unchanged: 0))
        XCTAssertEqual(try store.read(name: "bericht"), preview.proposed)
    }

    func testMalformedReportsFailClosed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let result = try LocalEvidenceTask.run(query: "Budget", mode: .literal, workspace: root)
        let original = try LocalEvidenceReport.assemble([result])
        for malformed in ["ordinary note", original.replacingOccurrences(of: "[a:1]", with: "[../a:1]"),
                          original.replacingOccurrences(of: "[a:1]", with: "[bericht:1]"),
                          original.replacingOccurrences(of: "[a:1]", with: "[a:999999999999999999999999]"),
                          original + "\n[a:1] Budget 42", original.replacingOccurrences(of: "1 enthalten.", with: "2 enthalten."),
                          original.replacingOccurrences(of: "Suchauftrag 1", with: "Suchauftrag 3")] {
            try store.apply(store.preview(name: "bericht", text: malformed), confirmedByOwner: true)
            XCTAssertThrowsError(try LocalEvidenceVerification.verifySaved(name: "bericht", workspace: root))
        }
        XCTAssertThrowsError(try LocalEvidenceVerification.verifySaved(name: "../a", workspace: root))
        XCTAssertThrowsError(try LocalEvidenceVerification.verifySaved(name: "missing", workspace: root))
        XCTAssertEqual(try store.read(name: "a"), "Budget 42")
    }

    func testRestrictedSavedReportBlocked() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let result = try LocalEvidenceTask.run(query: "Budget", mode: .literal, workspace: root)
        let original = try LocalEvidenceReport.assemble([result])
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        let edited = original.replacingOccurrences(of: "Budget 42", with: "Konto " + restricted)
        try store.apply(store.preview(name: "bericht", text: edited), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalEvidenceVerification.verifySaved(name: "bericht", workspace: root)) {
            XCTAssertEqual($0 as? LocalEvidenceVerification.Failure, .policyDenied)
        }
        XCTAssertEqual(try store.read(name: "a"), "Budget 42")
    }

}
