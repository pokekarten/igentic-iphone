import Foundation
import XCTest
@testable import iGenticApp

final class LocalEvidenceReportTests: XCTestCase {
    func testRealReportPreviewAndSaveReopenWithoutChangingSources() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        let source = "Budget 42\n\nRaum Zeder"
        try store.apply(store.preview(name: "a", text: source), confirmedByOwner: true)
        let results = try ["Raum", "Budget"].map { try LocalEvidenceTask.run(query: $0, mode: .literal, workspace: root) }
        let preview = try LocalEvidenceReport.preview(results, name: "bericht", store: store)
        XCTAssertTrue(preview.proposed.contains("Suchauftrag 1\n" + results[0].report))
        XCTAssertTrue(preview.proposed.hasSuffix(results[1].report))
        XCTAssertNil(try store.read(name: "bericht"))
        XCTAssertThrowsError(try LocalEvidenceReport.save(preview, store: store, confirmedByOwner: false))
        XCTAssertNil(try store.read(name: "bericht"))
        try LocalEvidenceReport.save(preview, store: store, confirmedByOwner: true)
        XCTAssertEqual(try LocalWorkspaceStore(directory: root).read(name: "bericht"), preview.proposed)
        XCTAssertEqual(try store.read(name: "a"), source)
        XCTAssertThrowsError(try LocalEvidenceReport.preview(results, name: "a", store: store)) {
            XCTAssertEqual($0 as? LocalEvidenceReport.Failure, .existingNote)
        }
        XCTAssertThrowsError(try LocalEvidenceReport.save(preview, store: store, confirmedByOwner: true))
    }

    func testOversizedReportFailsWithoutPartialWrite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        let line = "Budget Raum " + String(repeating: "x", count: 490)
        let source = Array(repeating: line, count: 8).joined(separator: "\n")
        try store.apply(store.preview(name: "a", text: source), confirmedByOwner: true)
        let results = try ["Budget", "Raum"].map { try LocalEvidenceTask.run(query: $0, mode: .literal, workspace: root) }
        XCTAssertThrowsError(try LocalEvidenceReport.preview(results, name: "bericht", store: store)) {
            XCTAssertEqual($0 as? LocalEvidenceReport.Failure, .tooLarge)
        }
        XCTAssertThrowsError(try LocalEvidenceReport.assemble([]))
        XCTAssertEqual(try store.listNames(), ["a"])
        XCTAssertEqual(try store.read(name: "a"), source)
    }

    func testStalePreviewCannotOverwriteNewNote() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let result = try LocalEvidenceTask.run(query: "Budget", mode: .literal, workspace: root)
        let preview = try LocalEvidenceReport.preview([result], name: "bericht", store: store)
        try store.apply(store.preview(name: "bericht", text: "Eigene Notiz"), confirmedByOwner: true)
        XCTAssertThrowsError(try LocalEvidenceReport.save(preview, store: store, confirmedByOwner: true)) {
            XCTAssertEqual($0 as? LocalWorkspaceError, .stalePreview)
        }
        XCTAssertEqual(try store.read(name: "bericht"), "Eigene Notiz")
    }
}
