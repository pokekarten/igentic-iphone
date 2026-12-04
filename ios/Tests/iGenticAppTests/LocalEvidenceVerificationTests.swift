import Foundation
import XCTest
@testable import iGenticApp

final class LocalEvidenceVerificationTests: XCTestCase {
    func testVerificationAfterEditsAndDeletion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\n\nRaum Zeder"), confirmedByOwner: true)
        try store.apply(store.preview(name: "b", text: "Budget 17"), confirmedByOwner: true)
        let results = try ["Raum", "Budget"].map { try LocalEvidenceTask.run(query: $0, mode: .literal, workspace: root) }
        XCTAssertEqual(try LocalEvidenceVerification.verify(results, workspace: root), .init(checked: 3, unchanged: 3))
        try store.apply(store.preview(name: "a", text: "Budget 99\n\nRaum Zeder"), confirmedByOwner: true)
        XCTAssertEqual(try LocalEvidenceVerification.verify(results, workspace: root), .init(checked: 3, unchanged: 2))
        try FileManager.default.removeItem(at: root.appendingPathComponent("b.txt"))
        let check = try LocalEvidenceVerification.verify(results, workspace: root)
        XCTAssertEqual(check, .init(checked: 3, unchanged: 1))
        XCTAssertEqual(check.changedOrMissing, 2)
        XCTAssertEqual(try store.read(name: "a"), "Budget 99\n\nRaum Zeder")
        XCTAssertNil(try store.read(name: "b"))
    }

    func testUnsafeSourceAndExactBytes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Café"), confirmedByOwner: true)
        let result = try LocalEvidenceTask.run(query: "Café", mode: .literal, workspace: root)
        try store.apply(store.preview(name: "a", text: "Cafe\u{301}"), confirmedByOwner: true)
        XCTAssertEqual(try LocalEvidenceVerification.verify([result], workspace: root), .init(checked: 1, unchanged: 0))
        let path = root.appendingPathComponent("a.txt")
        try FileManager.default.removeItem(at: path)
        try FileManager.default.createSymbolicLink(at: path, withDestinationURL: root.appendingPathComponent("absent"))
        XCTAssertThrowsError(try LocalEvidenceVerification.verify([result], workspace: root))
        XCTAssertThrowsError(try LocalEvidenceVerification.verify([], workspace: root))
    }
}
