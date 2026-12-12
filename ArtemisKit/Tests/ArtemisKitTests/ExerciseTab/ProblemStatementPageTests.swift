import XCTest
@testable import CourseView

@MainActor
final class ProblemStatementPageTests: XCTestCase {
    private func document(blockHeight: Int) -> String {
        "<!DOCTYPE html><html><body style='margin:0'><div style='height:\(blockHeight)px'></div></body></html>"
    }

    func testPageReportsTheHeightOfItsContent() async {
        let page = ProblemStatementPage()

        await page.show(html: document(blockHeight: 480), baseURL: nil)

        await waitUntil("the content height is reported") { page.height == 480 }
        XCTAssertEqual(page.height, 480)
    }

    func testPageFollowsAChangeOfItsContent() async {
        let page = ProblemStatementPage()
        await page.show(html: document(blockHeight: 200), baseURL: nil)
        await waitUntil("the first height is reported") { page.height == 200 }

        await page.show(html: document(blockHeight: 640), baseURL: nil)

        await waitUntil("the new height is reported") { page.height == 640 }
        XCTAssertEqual(page.height, 640)
    }
}
