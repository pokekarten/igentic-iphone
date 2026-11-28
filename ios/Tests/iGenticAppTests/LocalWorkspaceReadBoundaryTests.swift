import Foundation
import XCTest
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import iGenticApp

final class LocalWorkspaceReadBoundaryTests: XCTestCase {
    private func withStore(_ body: (LocalWorkspaceStore, URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalWorkspaceStore(directory: directory)
        _ = try store.listNames()
        try body(store, directory)
    }

    func testMissingEmptyAndExactByteLimit() throws {
        try withStore { store, dir in
            let path = dir.appendingPathComponent("note.txt")
            XCTAssertNil(try store.read(name: "note"))
            try Data().write(to: path)
            XCTAssertEqual(try store.read(name: "note"), "")
            let text = String(repeating: "ä", count: 4096)
            try Data(text.utf8).write(to: path)
            XCTAssertEqual(try store.read(name: "note"), text)
            try Data((text + "x").utf8).write(to: path)
            XCTAssertThrowsError(try store.read(name: "note")) {
                XCTAssertEqual($0 as? LocalWorkspaceError, .unsafeEntry)
            }
        }
    }

    func testDanglingSymlinkAndFIFOAreNotMissingNotes() throws {
        try withStore { store, dir in
            let link = dir.appendingPathComponent("link.txt")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dir.appendingPathComponent("missing"))
            XCTAssertThrowsError(try store.read(name: "link")) {
                XCTAssertEqual($0 as? LocalWorkspaceError, .unsafeEntry)
            }
            let fifo = dir.appendingPathComponent("pipe.txt")
            XCTAssertEqual(mkfifo(fifo.path, 0o600), 0)
            XCTAssertThrowsError(try store.read(name: "pipe")) {
                XCTAssertEqual($0 as? LocalWorkspaceError, .unsafeEntry)
            }
        }
    }

    func testC1ControlsRejectedByPreviewAndRead() throws {
        try withStore { store, dir in
            for value in [UInt32(0x80), 0x85, 0x9B, 0x9F] {
                let text = "a" + String(UnicodeScalar(value)!) + "b"
                XCTAssertThrowsError(try store.preview(name: "note", text: text)) {
                    XCTAssertEqual($0 as? LocalWorkspaceError, .invalidText)
                }
                try Data(text.utf8).write(to: dir.appendingPathComponent("note.txt"))
                XCTAssertThrowsError(try store.read(name: "note")) {
                    XCTAssertEqual($0 as? LocalWorkspaceError, .unsafeEntry)
                }
                try FileManager.default.removeItem(at: dir.appendingPathComponent("note.txt"))
            }
        }
    }

    func testLeadingBOMIsPreservedAndInvalidatesPreviousPreview() throws {
        try withStore { store, dir in
            try store.apply(try store.preview(name: "note", text: "original"), confirmedByOwner: true)
            let stale = try store.preview(name: "note", text: "replacement")
            let changed = Data("\u{FEFF}original".utf8)
            let path = dir.appendingPathComponent("note.txt")
            try changed.write(to: path)
            XCTAssertEqual(try store.read(name: "note").map { Data($0.utf8) }, changed)
            XCTAssertThrowsError(try store.apply(stale, confirmedByOwner: true)) {
                XCTAssertEqual($0 as? LocalWorkspaceError, .stalePreview)
            }
            XCTAssertEqual(try Data(contentsOf: path), changed)
        }
    }

    func testMalformedUTF8RejectedButLiteralReplacementScalarAccepted() throws {
        try withStore { store, dir in
            let path = dir.appendingPathComponent("note.txt")
            for invalid: [UInt8] in [[0x80], [0xC0, 0x80], [0xED, 0xA0, 0x80], [0xF0, 0x9F], [0xFF]] {
                try Data(invalid).write(to: path)
                XCTAssertThrowsError(try store.read(name: "note")) {
                    XCTAssertEqual($0 as? LocalWorkspaceError, .unsafeEntry)
                }
            }
            let valid = Data("\u{FEFF}\u{FFFD}e\u{0301}".utf8)
            try valid.write(to: path)
            XCTAssertEqual(try store.read(name: "note").map { Data($0.utf8) }, valid)
        }
    }

    func testTabsLineEndingsAndNonASCIITextRemainSupported() throws {
        try withStore { store, _ in
            let text = "Zeile\t1\r\n日本語 🙂\n"
            try store.apply(try store.preview(name: "note", text: text), confirmedByOwner: true)
            XCTAssertEqual(try store.read(name: "note"), text)
        }
    }
}
