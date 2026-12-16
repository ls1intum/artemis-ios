import Common
import SwiftUI
import UserStore
import XCTest
@testable import Navigation

/// The links of the about screen lead to pages of the signed-in server, for example the privacy policy, which the app has
/// no screen for. The app handles links of its server itself, so such a link has to be handed to the system explicitly.
@MainActor
final class OpensLinksInSystemTests: XCTestCase {
    private let navigation = NavigationController()

    /// Every `NavigationController` registers itself, and XCTest creates all test cases before it runs any.
    override func setUp() async throws {
        DeeplinkHandler.shared.setup(navigationController: navigation)
    }

    private func privacyPolicy() throws -> URL {
        let server = try XCTUnwrap(UserSessionFactory.shared.institution?.baseURL, "The test needs the server of the test host")
        return try XCTUnwrap(URL(string: "/privacy", relativeTo: server)).absoluteURL
    }

    func testPageOfTheServerWithoutScreenOpensInSystem() throws {
        XCTAssertEqual(OpenURLResultKind(ExternalLinkOpener.opensInSystem(try privacyPolicy())), .systemAction)
        XCTAssertFalse(navigation.showDeeplinkNotSupported, "The link must not end in the alert that it is not supported")
    }

    func testPageOfTheServerWithoutScreenIsNotSupportedInContent() throws {
        XCTAssertTrue(DeeplinkHandler.shared.handle(url: try privacyPolicy()), "The app handles the links of its server itself")
        XCTAssertTrue(navigation.showDeeplinkNotSupported, "Content links keep the alert with the option to open the page in the browser")
    }

    func testLinkToAnotherAppIsNotOpened() throws {
        let link = try XCTUnwrap(URL(string: "tel:+49891234"))

        XCTAssertEqual(OpenURLResultKind(ExternalLinkOpener.opensInSystem(link)), .discarded)
    }
}
