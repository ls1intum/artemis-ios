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

    func testOnlyTheOwnLoadMayNavigateTheMainFrame() {
        var gate = ProblemStatementPage.NavigationGate()
        XCTAssertEqual(gate.decide(targetIsMainFrame: true), .cancel, "nothing was loaded by the app yet")

        _ = gate.expectOwnLoad()
        XCTAssertEqual(gate.decide(targetIsMainFrame: true), .allow)
        XCTAssertEqual(gate.decide(targetIsMainFrame: true), .cancel,
                       "a redirect or a script during or after the load is a second navigation")
    }

    func testALoadThatEndsLeavesNoPermissionBehind() {
        var gate = ProblemStatementPage.NavigationGate()
        let load = gate.expectOwnLoad()

        gate.finishOwnLoad(load)

        XCTAssertEqual(gate.decide(targetIsMainFrame: true), .cancel)
    }

    func testAnOlderLoadEndingDoesNotCancelANewerOne() {
        var gate = ProblemStatementPage.NavigationGate()
        let older = gate.expectOwnLoad()
        _ = gate.expectOwnLoad()

        gate.finishOwnLoad(older)

        XCTAssertEqual(gate.decide(targetIsMainFrame: true), .allow)
    }

    func testNavigationIntoANewWindowIsCancelled() {
        var gate = ProblemStatementPage.NavigationGate()
        _ = gate.expectOwnLoad()

        XCTAssertEqual(gate.decide(targetIsMainFrame: nil), .cancel)
        XCTAssertEqual(gate.decide(targetIsMainFrame: true), .allow, "the own load is still possible afterwards")
    }

    func testFramesInsideThePageStayUsable() {
        var gate = ProblemStatementPage.NavigationGate()

        XCTAssertEqual(gate.decide(targetIsMainFrame: false), .allow)
    }
}
