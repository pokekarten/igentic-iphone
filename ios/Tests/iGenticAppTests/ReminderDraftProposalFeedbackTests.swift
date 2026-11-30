import AgentCore
import XCTest
@testable import iGenticApp

final class ReminderDraftProposalFeedbackTests: XCTestCase {
    func testEveryRejectionHasDistinctActionableFeedback() {
        let cases: [(ReminderDraftRejectionReason?, String)] = [
            (.abstained, "woran und wann"),
            (.titleRejected, "Titel"),
            (.invalidLocalDate, "Datum und Uhrzeit"),
            (.dateNotFuture, "Zukunft"),
            (.invalidExplicitFormat, "JJJJ-MM-TT"),
            (nil, "manuell")
        ]
        let messages = cases.map { reason, expected in
            let message = ReminderDraftProposalFeedback.invalidProposalMessage(reason: reason)
            XCTAssertTrue(message.contains(expected))
            return message
        }
        XCTAssertEqual(Set(messages).count, cases.count)
    }
}
