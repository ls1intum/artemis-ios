import WebKit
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

    // MARK: Links and wide tables

    private func open(_ link: String) async throws -> [URL] {
        let page = ProblemStatementPage()
        var opened: [URL] = []
        page.onLink = { opened.append($0) }
        let html = "<!DOCTYPE html><html><body>\(link)</body></html>"
        await page.show(html: html, baseURL: URL(string: "https://example.invalid"))
        _ = try await page.page.callJavaScript("document.querySelector('a').click()")
        // The decision about a later navigation of the same page comes after the one about the first.
        await page.show(html: html, baseURL: URL(string: "https://example.invalid"))
        return opened
    }

    func testATappedLinkIsHandedToTheApp() async throws {
        let opened = try await open("<a href='https://elsewhere.invalid/docs'>Docs</a>")

        XCTAssertEqual(opened.map(\.absoluteString), ["https://elsewhere.invalid/docs"])
    }

    func testATappedLinkForANewWindowIsHandedToTheApp() async throws {
        let opened = try await open("<a target='_blank' href='https://elsewhere.invalid/docs'>Docs</a>")

        XCTAssertEqual(opened.map(\.absoluteString), ["https://elsewhere.invalid/docs"])
    }

    func testARelativeLinkLeadsToTheServer() async throws {
        let opened = try await open("<a href='/courses/1/exercises/2'>Exercise</a>")

        XCTAssertEqual(opened.map(\.absoluteString), ["https://example.invalid/courses/1/exercises/2"])
    }

    func testALinkWithinTheProblemStatementDoesNotLeaveIt() async throws {
        let opened = try await open("<a href='#part-2'>Part 2</a>")

        XCTAssertEqual(opened, [])
    }

    func testAWideTableScrollsInsteadOfLeavingThePage() async throws {
        let page = ProblemStatementPage()
        let html = "<!DOCTYPE html><html><body><table><tr><td><div style='width:3000px'>Wide</div></td></tr></table></body></html>"
        await page.show(html: html, baseURL: nil)

        let result = try await page.page.callJavaScript("""
        const table = document.querySelector('table');
        return getComputedStyle(table).overflowX === 'auto' && table.scrollWidth > table.clientWidth
            && document.body.scrollWidth <= document.body.clientWidth;
        """)

        XCTAssertEqual(result as? Bool, true)
    }

    // MARK: Navigation

    private let page = "about:blank"

    private func decide(_ gate: inout ProblemStatementPage.NavigationGate, mainFrame: Bool? = true,
                        url: String? = "about:blank", programmatic: Bool = true) -> WKNavigationActionPolicy {
        gate.decide(targetIsMainFrame: mainFrame, url: url, isProgrammatic: programmatic)
    }

    func testOnlyTheOwnLoadMayNavigateTheMainFrame() {
        var gate = ProblemStatementPage.NavigationGate()
        XCTAssertEqual(decide(&gate), .cancel, "nothing was loaded by the app yet")

        _ = gate.expectOwnLoad(url: page)
        XCTAssertEqual(decide(&gate), .allow)
        XCTAssertEqual(decide(&gate), .cancel, "a redirect or a script during or after the load is a second navigation")
    }

    func testANavigationToAnotherAddressDoesNotUseUpTheOwnLoad() {
        var gate = ProblemStatementPage.NavigationGate()
        _ = gate.expectOwnLoad(url: "https://example.invalid/")

        XCTAssertEqual(decide(&gate, url: "https://elsewhere.invalid/"), .cancel,
                       "a script of the previous document that fires while the load starts")
        XCTAssertEqual(decide(&gate, url: "https://example.invalid/"), .allow)
    }

    func testTheOwnLoadMatchesWhenWebKitAddsATrailingSlash() {
        var gate = ProblemStatementPage.NavigationGate()
        _ = gate.expectOwnLoad(url: "https://example.invalid")

        XCTAssertEqual(decide(&gate, url: "https://example.invalid/"), .allow)
    }

    func testALinkOrFormNavigationDoesNotUseUpTheOwnLoad() {
        var gate = ProblemStatementPage.NavigationGate()
        _ = gate.expectOwnLoad(url: page)

        XCTAssertEqual(decide(&gate, programmatic: false), .cancel)
        XCTAssertEqual(decide(&gate), .allow)
    }

    func testALoadThatEndsLeavesNoPermissionBehind() {
        var gate = ProblemStatementPage.NavigationGate()
        let load = gate.expectOwnLoad(url: page)

        gate.finishOwnLoad(load)

        XCTAssertEqual(decide(&gate), .cancel)
    }

    func testAnOlderLoadEndingDoesNotCancelANewerOne() {
        var gate = ProblemStatementPage.NavigationGate()
        let older = gate.expectOwnLoad(url: page)
        _ = gate.expectOwnLoad(url: page)

        gate.finishOwnLoad(older)

        XCTAssertEqual(decide(&gate), .allow)
    }

    func testNavigationIntoANewWindowIsCancelled() {
        var gate = ProblemStatementPage.NavigationGate()
        _ = gate.expectOwnLoad(url: page)

        XCTAssertEqual(decide(&gate, mainFrame: nil), .cancel)
        XCTAssertEqual(decide(&gate), .allow, "the own load is still possible afterwards")
    }

    func testFramesInsideThePageStayUsable() {
        var gate = ProblemStatementPage.NavigationGate()

        XCTAssertEqual(decide(&gate, mainFrame: false), .allow)
    }
}
