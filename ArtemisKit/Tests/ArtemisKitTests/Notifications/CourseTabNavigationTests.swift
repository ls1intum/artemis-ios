import Navigation
import SwiftUI
import XCTest
@testable import Notifications

/// A navigation bar that a split view replaces later makes the floating tab bar of an iPad cover the bars of the split view.
@MainActor
final class CourseTabNavigationTests: XCTestCase {
    func testNoNavigationBarNextToTheFloatingTabBar() throws {
        XCTAssertEqual(try navigationBarCount(sizeClass: .regular, isPad: true), 0)
    }

    func testNavigationBarWithTheWayBackOtherwise() throws {
        XCTAssertEqual(try navigationBarCount(sizeClass: .compact, isPad: true), 1)
        XCTAssertEqual(try navigationBarCount(sizeClass: .compact, isPad: false), 1)
        XCTAssertEqual(try navigationBarCount(sizeClass: .regular, isPad: false), 1)
    }

    private func navigationBarCount(sizeClass: UserInterfaceSizeClass, isPad: Bool) throws -> Int {
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIHostingController(rootView: CourseTabNavigation(isPad: isPad) { Text(verbatim: "Lorem ipsum") }
            .courseToolbar(title: "Course")
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(NavigationController()))
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        var pending: [UIView] = [window]
        var count = 0
        while let view = pending.popLast() {
            if view is UINavigationBar {
                count += 1
            }
            pending += view.subviews
        }
        return count
    }
}
