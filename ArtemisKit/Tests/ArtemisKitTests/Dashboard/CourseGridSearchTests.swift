import Navigation
import SwiftUI
import XCTest
@testable import CourseRegistration
@testable import Dashboard

/// The keyboard of the dashboard search would cover the tab bar of a course that is opened from the results.
@MainActor
final class CourseGridSearchTests: XCTestCase {
    private struct Dashboard: View {
        @Namespace private var namespace
        let viewModel: DashboardViewModel

        var body: some View {
            NavigationStack {
                CourseGrid(namespace: namespace, viewModel: viewModel)
            }
        }
    }

    func testOpeningACourseEndsTheSearchFocus() async throws {
        let navigation = NavigationController()
        let viewModel = DashboardViewModel(courseService: CourseServiceStub())
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIHostingController(rootView: Dashboard(viewModel: viewModel).environment(navigation))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let searchField = try await focusedSearchField(in: window)

        navigation.selectedCourse = CoursePath(id: 1)

        try await waitUntil("the search field is no longer focused") { !searchField.isFirstResponder }
    }

    func testOpeningTheCourseRegistrationEndsTheSearchFocus() async throws {
        let viewModel = DashboardViewModel(courseService: CourseServiceStub(),
                                           courseRegistrationService: CourseRegistrationServiceStub())
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIHostingController(rootView: Dashboard(viewModel: viewModel).environment(NavigationController()))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let searchField = try await focusedSearchField(in: window)

        viewModel.isCourseRegistrationPresented = true

        try await waitUntil("the search field is no longer focused") { !searchField.isFirstResponder }
    }

    private func focusedSearchField(in window: UIWindow) async throws -> UISearchTextField {
        try await waitUntil("the search field is shown") { searchField(in: window) != nil }
        let searchField = try XCTUnwrap(self.searchField(in: window))
        searchField.becomeFirstResponder()
        try await waitUntil("the search field is focused") { searchField.isFirstResponder }
        // The field ignores a change of the focus while the search is still being presented.
        try await waitUntil("the search is presented") {
            guard let search = searchController(in: window) else { return false }
            return search.isActive && !search.isBeingPresented && search.transitionCoordinator == nil
        }
        return searchField
    }

    private func searchController(in window: UIWindow) -> UISearchController? {
        var pending = [window.rootViewController].compactMap { $0 }
        while let controller = pending.popLast() {
            if let search = controller.navigationItem.searchController {
                return search
            }
            pending += controller.children
        }
        return nil
    }

    private func searchField(in window: UIWindow) -> UISearchTextField? {
        var pending: [UIView] = [window]
        while let view = pending.popLast() {
            if let field = view as? UISearchTextField {
                return field
            }
            pending += view.subviews
        }
        return nil
    }

    private func waitUntil(_ description: String,
                           file: StaticString = #filePath,
                           line: UInt = #line,
                           condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting until \(description)", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
