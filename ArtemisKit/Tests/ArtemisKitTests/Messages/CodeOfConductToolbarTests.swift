import Common
import Navigation
import Notifications
import SharedModels
import SwiftUI
import XCTest
@testable import Messages

/// Whoever has not accepted the code of conduct still needs the navigation bar of the course, which leads back to the
/// dashboard.
@MainActor
final class CodeOfConductToolbarTests: XCTestCase {
    private struct Service: CodeOfConductService {
        func acceptCodeOfConduct(for courseId: Int) async -> NetworkResponse {
            .success
        }

        func getAgreement(for courseId: Int) async -> DataState<Bool> {
            .done(response: false)
        }

        func getResponsibleUsers(for courseId: Int) async -> DataState<[ResponsibleUserDTO]> {
            .done(response: [])
        }

        func getTemplate() async -> DataState<String> {
            .loading
        }
    }

    private func navigationBars(in window: UIWindow) -> [UINavigationBar] {
        var pending: [UIView] = [window]
        var found = [UINavigationBar]()
        while let view = pending.popLast() {
            if let bar = view as? UINavigationBar {
                found.append(bar)
            }
            pending += view.subviews
        }
        return found
    }

    private func assertCourseToolbar(sizeClass: UserInterfaceSizeClass, width: CGFloat, line: UInt = #line) async throws {
        // With a code of conduct of its own, the course asks the service for the agreement instead of the storage of the device.
        var courseWithCodeOfConduct = Course(id: 1, courseInformationSharingConfiguration: .communicationAndMessaging)
        courseWithCodeOfConduct.courseInformationSharingMessagingCodeOfConduct = "Lorem ipsum"
        let course = CourseForOverviewDTO(course: courseWithCodeOfConduct)
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: width, height: 874))
        window.rootViewController = UIHostingController(rootView: MessagesTabView(course: course, codeOfConductService: Service())
            .courseToolbar(title: "Course")
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(NavigationController()))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let deadline = ContinuousClock.now + .seconds(10)
        while navigationBars(in: window).first?.topItem?.title != "Course", ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertEqual(navigationBars(in: window).map { $0.topItem?.title }, ["Course"], line: line)
        XCTAssertFalse(navigationBars(in: window).first?.topItem?.leadingItemGroups.isEmpty ?? true, "The way back is missing", line: line)
    }

    func testUnacceptedCodeOfConductShowsTheCourseToolbar() async throws {
        try await assertCourseToolbar(sizeClass: .compact, width: 402)
    }

    func testUnacceptedCodeOfConductShowsTheCourseToolbarOnAWideScreen() async throws {
        try await assertCourseToolbar(sizeClass: .regular, width: 1000)
    }
}
