import Observation
import SwiftUI
import XCTest
@testable import Extensions

@MainActor
@Observable
private final class CountingModel {
    static var created = 0

    init() {
        Self.created += 1
    }
}

private struct CountingView: View {
    @LazyViewModel var model: CountingModel

    init() {
        _model = LazyViewModel(wrappedValue: CountingModel())
    }

    var body: some View {
        Text(String(describing: ObjectIdentifier(model)))
    }
}

private struct DefaultValueStateView: View {
    @State private var model = CountingModel()

    var body: some View {
        Text(String(describing: ObjectIdentifier(model)))
    }
}

private struct InitializerStateView: View {
    @State private var model: CountingModel

    init() {
        model = CountingModel()
    }

    var body: some View {
        Text(String(describing: ObjectIdentifier(model)))
    }
}

@MainActor
final class LazyViewModelTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        CountingModel.created = 0
    }

    /// Shows the initial view and then replaces it three times, as a parent does whenever its body is evaluated.
    private func showAndRebuild<Content: View>(_ make: () -> Content) throws {
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        let controller = UIHostingController(rootView: make())
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()

        for _ in 0..<3 {
            controller.rootView = make()
            controller.view.layoutIfNeeded()
        }
        window.isHidden = true
    }

    func testModelIsOnlyCreatedWhenItIsRead() {
        var made = 0
        let box = LazyModelBox<CountingModel> {
            made += 1
            return CountingModel()
        }

        XCTAssertFalse(box.isCreated)
        XCTAssertEqual(made, 0)

        let model = box.value
        XCTAssertIdentical(model, box.value)
        XCTAssertEqual(made, 1)
        XCTAssertTrue(box.isCreated)
    }

    func testViewsThatTheParentCreatesAgainShareOneModel() throws {
        try showAndRebuild { CountingView() }

        XCTAssertEqual(CountingModel.created, 1)
    }

    func testStateDefaultValueIsEvaluatedOnce() throws {
        try showAndRebuild { DefaultValueStateView() }

        XCTAssertEqual(CountingModel.created, 1)
    }

    /// The reason for `LazyViewModel`: a model that needs the view's arguments cannot be a default value. If this
    /// starts to fail because SwiftUI evaluates it once, `LazyViewModel` can be replaced by plain `@State`.
    func testStateThatTheInitializerAssignsIsEvaluatedAgainWhenTheParentRebuildsTheView() throws {
        try showAndRebuild { InitializerStateView() }

        XCTAssertGreaterThan(CountingModel.created, 1)
    }
}
