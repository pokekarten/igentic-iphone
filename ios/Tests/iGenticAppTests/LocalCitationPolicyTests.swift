import Foundation
import XCTest
@testable import iGenticApp

final class LocalCitationPolicyTests: XCTestCase {
    func testRestrictedEditDeniesLiveCitationComparison() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let original = try LocalEvidenceTask.run(query: "Budget", mode: .literal, workspace: root)
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        let updated = "Budget 42\nKonto " + restricted
        try store.apply(store.preview(name: "a", text: updated), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalEvidenceVerification.verify([original], workspace: root)) {
            XCTAssertEqual($0 as? LocalEvidenceVerification.Failure, .policyDenied)
        }
        XCTAssertEqual(try store.read(name: "a"), updated)
        try store.apply(store.preview(name: "a", text: "Budget 42\nRaum Zeder"), confirmedByOwner: true)
        XCTAssertEqual(try LocalEvidenceVerification.verify([original], workspace: root), .init(checked: 1, unchanged: 1))
    }

    func testRestrictedEditDeniesSavedCitationComparison() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let original = try LocalEvidenceTask.run(query: "Budget", mode: .literal, workspace: root)
        let saved = try LocalEvidenceReport.preview([original], name: "report", store: store)
        try LocalEvidenceReport.save(saved, store: store, confirmedByOwner: true)
        XCTAssertEqual(try LocalEvidenceVerification.verifySaved(name: "report", workspace: root), .init(checked: 1, unchanged: 1))
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        let updated = "Budget 42\nKonto " + restricted
        try store.apply(store.preview(name: "a", text: updated), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalEvidenceVerification.verifySaved(name: "report", workspace: root)) {
            XCTAssertEqual($0 as? LocalEvidenceVerification.Failure, .policyDenied)
        }
        XCTAssertEqual(try store.read(name: "a"), updated)
        XCTAssertEqual(try store.read(name: "report"), saved.proposed)
        try store.apply(store.preview(name: "a", text: "Budget 99"), confirmedByOwner: true)
        XCTAssertEqual(try LocalEvidenceVerification.verifySaved(name: "report", workspace: root), .init(checked: 1, unchanged: 0))
    }
}
