import XCTest
@testable import iGenticApp

final class LocalEvidencePlannerTests: XCTestCase {
    typealias Planner = LocalEvidencePlanner
    func testModeAndOutcomeDetermineBoundedNextAction() {
        let zero = Planner.Observation(action: .literal, matched: 0, included: 0)
        let omitted = Planner.Observation(action: .literal, matched: 1, included: 0)
        let success = Planner.Observation(action: .allTerms, matched: 2, included: 2)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: []), .literal)
        XCTAssertEqual(Planner.allowedNext(mode: .allTerms, history: []), .allTerms)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: [zero]), .allTerms)
        XCTAssertEqual(Planner.allowedNext(mode: .literal, history: [zero]), .stop)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: [omitted]), .stop)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: [zero, success]), .finish)
        XCTAssertEqual(Planner.allowedNext(mode: .allTerms, history: [success]), .finish)
    }

    func testMalformedAndExcessHistoryFailsClosed() {
        let zero = Planner.Observation(action: .literal, matched: 0, included: 0)
        let bad = Planner.Observation(action: .literal, matched: 0, included: 1)
        let success = Planner.Observation(action: .literal, matched: 1, included: 1)
        let all = Planner.Observation(action: .allTerms, matched: 1, included: 1)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: [bad]), .stop)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: [all]), .stop)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: [zero, zero]), .stop)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: [success, all]), .stop)
        XCTAssertEqual(Planner.allowedNext(mode: .adaptive, history: [zero, all, all]), .stop)
    }
}
