import SwiftUI
import XCTest
@testable import ArtemisKit
@testable import Navigation

/// Hosts the presentation structure of `RootView`: the course is a full screen cover above the root.
@MainActor
final class OtherServerLinkAlertTests: XCTestCase {
    private let link = URL(string: "https://other.example.org/courses/3/communication?conversationId=275")
    private let server = URL(string: "https://artemis.example.org")

    /// Without animations the cover and the alert are on screen as soon as they are presented, so the test does not
    /// depend on how long UIKit needs for a transition while other tests have windows open.
    override func setUp() async throws {
        UIView.setAnimationsEnabled(false)
    }

    override func tearDown() async throws {
        UIView.setAnimationsEnabled(true)
    }

    func testAlertAppearsAboveOpenCourseWithoutClosingIt() async throws {
        let navigation = NavigationController()
        navigation.selectedCourse = CoursePath(id: 3)
        let (window, host) = try show(CoverHost(navigation: navigation))
        defer { window.isHidden = true }
        for _ in 0..<200 where host.presentedViewController == nil { try await Task.sleep(for: .milliseconds(10)) }
        let cover = try XCTUnwrap(host.presentedViewController, "The course cover must be open before the link arrives")

        navigation.showOtherServerLink(url: try XCTUnwrap(link), serverURL: server)
        for _ in 0..<200 where !(cover.presentedViewController is UIAlertController) { try await Task.sleep(for: .milliseconds(10)) }

        XCTAssertTrue(cover.presentedViewController is UIAlertController, "The alert must be presented above the open course")
        XCTAssertIdentical(host.presentedViewController, cover, "The course stays open")
        XCTAssertEqual(navigation.selectedCourse?.id, 3)
    }

    func testAlertAppearsOnRootWithoutOpenCourse() async throws {
        let navigation = NavigationController()
        let (window, host) = try show(CoverHost(navigation: navigation))
        defer { window.isHidden = true }

        navigation.showOtherServerLink(url: try XCTUnwrap(link), serverURL: server)
        for _ in 0..<200 where !(host.presentedViewController is UIAlertController) { try await Task.sleep(for: .milliseconds(10)) }

        XCTAssertTrue(host.presentedViewController is UIAlertController)
    }

    private func show(_ view: CoverHost) throws -> (UIWindow, UIViewController) {
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        return (window, host)
    }
}

private struct CoverHost: View {
    let navigation: NavigationController

    var body: some View {
        Color.clear
            .fullScreenCover(item: Bindable(navigation).selectedCourse) { _ in
                Color.clear
                    .modifier(OtherServerLinkAlertModifier(navigationController: navigation, isPresenter: true))
            }
            .modifier(OtherServerLinkAlertModifier(navigationController: navigation, isPresenter: navigation.selectedCourse == nil))
    }
}
