import Common
import Foundation
import Navigation
import SharedModels
import SwiftUI
import Synchronization
import XCTest
@testable import CourseView
@testable import Dashboard

/// Never answers a request for the exercises of these tests, but records whether it was cancelled. It stays registered,
/// because a view can still send a request after the end of a test, which must not reach a server.
private final class PendingURLProtocol: URLProtocol {
    struct Requests {
        var started = [URL]()
        var cancelled = [URL]()
    }

    static let firstExerciseId = 990_010
    static let secondExerciseId = 990_011
    static let requests = Mutex(Requests())

    override static func canInit(with request: URLRequest) -> Bool {
        let components = request.url?.pathComponents ?? []
        return components.contains("\(firstExerciseId)") || components.contains("\(secondExerciseId)")
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.requests.withLock { $0.started.append(url) }
    }

    override func stopLoading() {
        guard let url = request.url else { return }
        Self.requests.withLock { $0.cancelled.append(url) }
    }
}

/// On an iPhone the detail column stays alive while the list is shown. An exercise that is opened after another one must
/// not appear in the navigation stack of the former one, which leaves the screen at that moment, so that the exercise
/// disappears again and what it loads is cancelled.
@MainActor
final class ExerciseDetailLoadingTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        PendingURLProtocol.requests.withLock { $0 = .init() }
        URLProtocol.registerClass(PendingURLProtocol.self)
    }

    func testOpeningASecondExerciseDoesNotCancelItsLoading() async throws {
        let exercises = try [quiz(id: PendingURLProtocol.firstExerciseId), quiz(id: PendingURLProtocol.secondExerciseId)]
        let course = CourseForOverviewDTO.mock
        let model = CourseViewModel(course: course, availableTabs: .init(), courseService: CourseServiceStub())
        model.exercisesOverview = .done(response: try overview(of: exercises))
        let navigation = NavigationController()
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIHostingController(rootView: ExerciseListView(viewModel: model).environment(navigation))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        try await waitUntil("the exercises are listed") { !exerciseCells(in: window).isEmpty }
        try tapExercise(0, in: window)
        try await waitUntil("the first exercise is open") { isDetailOpen(in: window) }
        navigationControllers(in: window).first { $0.viewControllers.count > 1 }?.popViewController(animated: true)
        try await waitUntil("the list is shown again") { isListShown(in: window) }
        try tapExercise(1, in: window)
        try await waitUntil("the second exercise is open") { isDetailOpen(in: window) }
        try await waitUntil("the second exercise is loading") { !requests(\.started, ofExercise: PendingURLProtocol.secondExerciseId).isEmpty }

        XCTAssertEqual(requests(\.cancelled, ofExercise: PendingURLProtocol.secondExerciseId), [])
    }

    /// Selects the exercise in the list like a tap. The list opens it in another way than a changed selection does.
    private func tapExercise(_ index: Int, in window: UIWindow) throws {
        let list = try XCTUnwrap(list(in: window))
        let cells = exerciseCells(in: window)
        let indexPath = try XCTUnwrap(cells.indices.contains(index) ? cells[index] : nil, "The list does not show the exercise")
        list.selectItem(at: indexPath, animated: true, scrollPosition: [])
        list.delegate?.collectionView?(list, didSelectItemAt: indexPath)
        list.delegate?.collectionView?(list, performPrimaryActionForItemAt: indexPath)
    }

    /// The cells that can be selected, which excludes the header of the group.
    private func exerciseCells(in window: UIWindow) -> [IndexPath] {
        guard let list = list(in: window) else { return [] }
        return (0..<list.numberOfSections)
            .flatMap { section in (0..<list.numberOfItems(inSection: section)).map { IndexPath(item: $0, section: section) } }
            .filter { list.delegate?.collectionView?(list, shouldSelectItemAt: $0) ?? true }
    }

    private func list(in window: UIWindow) -> UICollectionView? {
        var pending: [UIView] = [window]
        while let view = pending.popLast() {
            if let list = view as? UICollectionView {
                return list
            }
            pending += view.subviews
        }
        return nil
    }

    private func quiz(id: Int) throws -> Exercise {
        let json = #"{"type": "quiz", "id": \#(id), "title": "Quiz", "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY"}"#
        return try JSONDecoder().decode(Exercise.self, from: Data(json.utf8))
    }

    private func overview(of exercises: [Exercise]) throws -> CourseExercisesForOverviewDTO {
        let json = try JSONEncoder().encode(["exercises": exercises])
        return try JSONDecoder().decode(CourseExercisesForOverviewDTO.self, from: json)
    }

    private func requests(_ kind: KeyPath<PendingURLProtocol.Requests, [URL]>, ofExercise id: Int) -> [URL] {
        PendingURLProtocol.requests.withLock { $0[keyPath: kind] }.filter { $0.pathComponents.contains("\(id)") }
    }

    private func isDetailOpen(in window: UIWindow) -> Bool {
        navigationControllers(in: window).contains { $0.viewControllers.count > 1 && $0.transitionCoordinator == nil }
    }

    private func isListShown(in window: UIWindow) -> Bool {
        navigationControllers(in: window).allSatisfy { $0.viewControllers.count == 1 && $0.transitionCoordinator == nil }
    }

    private func navigationControllers(in window: UIWindow) -> [UINavigationController] {
        var pending = [window.rootViewController].compactMap { $0 }
        var found = [UINavigationController]()
        while let controller = pending.popLast() {
            if let navigation = controller as? UINavigationController {
                found.append(navigation)
            }
            pending += controller.children
        }
        return found
    }

    private func waitUntil(_ description: String,
                           file: StaticString = #filePath,
                           line: UInt = #line,
                           condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting until \(description)", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
