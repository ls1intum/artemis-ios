import Foundation
import SharedModels
import XCTest
@testable import Faq

/// VoiceOver reads everything that the row of an FAQ shows.
final class FaqAccessibilityLabelTests: XCTestCase {
    private func label(state: String) throws -> String {
        let json = ##"{"id":1,"questionTitle":"Lorem?","questionAnswer":"Ipsum","faqState":"\##(state)","##
            + ##""categories":["{\"color\":\"#000000\",\"category\":\"Bonus\"}"]}"##
        return try JSONDecoder().decode(FaqDTO.self, from: Data(json.utf8)).accessibilityLabel
    }

    func testCategoriesAreReadBetweenQuestionAndAnswer() throws {
        XCTAssertEqual(try label(state: "ACCEPTED"), "Lorem?, Bonus, Ipsum")
    }

    func testAProposedFaqIsReadAsSuch() throws {
        XCTAssertEqual(try label(state: "PROPOSED"), "\(String(localized: .proposedDescription)), Lorem?, Bonus, Ipsum")
    }
}
