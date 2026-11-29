import XCTest
@testable import AgentCore

final class MixedDecisionWireTests: XCTestCase {
    func testFixturesRoundTripAndExactScope() throws {
        let fixtures = try MixedDecisionWire.fixtures()
        XCTAssertEqual(fixtures.count, 6)
        for (request, expected) in fixtures {
            let reply = MixedDecisionWire.Reply(text: " \n{ \"choice\" : \"\(expected.rawValue)\" }\t", generatedTokens: 10, endedNaturally: true)
            XCTAssertEqual(try MixedDecisionWire.decode(reply, for: request), expected)
        }
        let single = try MixedDecisionWire.plan(goal: "Search", query: "Budget", note: "")
        XCTAssertEqual(single.allowed, [.search])
        XCTAssertThrowsError(try MixedDecisionWire.decode(.init(text: "{\"choice\":\"note\"}", generatedTokens: 8, endedNaturally: true), for: single))
    }

    func testRejectsMalformedAndTruncatedReplies() throws {
        let request = try MixedDecisionWire.plan(goal: "Budget", query: "Budget", note: "a")
        for text in ["{\"choice\":\"search\",\"choice\":\"note\"}", "{\"choice\":\"search\",\"path\":\"a\"}", "```json\n{\"choice\":\"search\"}\n```", "{\"choice\":\"se arch\"}", "{\"choice\":\"\\u0073earch\"}", "{\"choice\":\"finish\"}", "{\"choice\":\"search\"}extra", String(repeating: " ", count: 257)] {
            XCTAssertThrowsError(try MixedDecisionWire.decode(.init(text: text, generatedTokens: 8, endedNaturally: true), for: request), text)
        }
        for (count, stop) in [(0, true), (48, true), (8, false)] {
            XCTAssertThrowsError(try MixedDecisionWire.decode(.init(text: "{\"choice\":\"search\"}", generatedTokens: count, endedNaturally: stop), for: request))
        }
    }

    func testInputBoundsAndJSONEscaping() throws {
        let request = try MixedDecisionWire.plan(goal: "\"\n}", query: "Budget", note: "a")
        XCTAssertTrue(request.prompt.contains("\\\"\\n}"))
        XCTAssertThrowsError(try MixedDecisionWire.plan(goal: "Goal", query: "", note: ""))
        XCTAssertThrowsError(try MixedDecisionWire.plan(goal: "Goal", query: String(repeating: "a", count: 129), note: "a"))
        XCTAssertThrowsError(try MixedDecisionWire.continuation(goal: "Goal", completed: .search, included: 9, total: 9, next: .note))
        XCTAssertThrowsError(try MixedDecisionWire.continuation(goal: "Goal", completed: .search, included: 1, total: 1, next: .search))
    }
}
