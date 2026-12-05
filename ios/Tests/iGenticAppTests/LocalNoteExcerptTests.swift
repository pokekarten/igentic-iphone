import Foundation
import XCTest
@testable import iGenticApp

final class LocalNoteExcerptTests: XCTestCase {
    func testRealNoteOverviewPreservesLineNumbersAndBounds() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        let text = "Budget 42\n\n" + String(repeating: "x", count: 513) + "\n" + (1...9).map { "Raum \($0)" }.joined(separator: "\n")
        try store.apply(store.preview(name: "a", text: text), confirmedByOwner: true)
        let result = try LocalNoteExcerpt.run(name: "a", workspace: root)
        XCTAssertEqual(result.includedLines, 8)
        XCTAssertEqual(result.nonemptyLines, 11)
        XCTAssertTrue(result.report.contains("[a:1] Budget 42\n[a:4] Raum 1"))
        XCTAssertTrue(result.report.hasSuffix("[a:10] Raum 7"))
        XCTAssertTrue(result.report.contains("ausgelassen: 3"))
        XCTAssertFalse(result.report.contains("Raum 9"))
        XCTAssertEqual(try store.read(name: "a"), text)
        XCTAssertEqual(try store.listNames(), ["a"])
    }

    func testRestrictedContentInOmittedLineBlocksWholeOverview() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        let text = Array(repeating: "Budget 42", count: 8).joined(separator: "\n") + "\nKonto " + restricted
        try store.apply(store.preview(name: "a", text: text), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalNoteExcerpt.run(name: "a", workspace: root)) {
            XCTAssertEqual($0 as? LocalNoteExcerpt.Failure, .policyDenied)
        }
        XCTAssertEqual(try store.read(name: "a"), text)
    }

    func testMissingInvalidAndEmptyNoteNeverCreatesOrMutatesWorkspace() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertThrowsError(try LocalNoteExcerpt.run(name: "a", workspace: root))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: " \n\t"), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalNoteExcerpt.run(name: "a", workspace: root)) {
            XCTAssertEqual($0 as? LocalNoteExcerpt.Failure, .noEvidence)
        }
        XCTAssertThrowsError(try LocalNoteExcerpt.run(name: "b", workspace: root)) {
            XCTAssertEqual($0 as? LocalNoteExcerpt.Failure, .missingNote)
        }
        XCTAssertThrowsError(try LocalNoteExcerpt.run(name: "../a", workspace: root)) {
            XCTAssertEqual($0 as? LocalWorkspaceError, .invalidName)
        }
        XCTAssertEqual(try store.listNames(), ["a"])
        XCTAssertEqual(try store.read(name: "a"), " \n\t")
    }
}
