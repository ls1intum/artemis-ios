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

@MainActor
final class LazyViewModelTests: XCTestCase {
    override func setUp() {
        super.setUp()
        CountingModel.created = 0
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
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        let controller = UIHostingController(rootView: CountingView())
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()

        // Each assignment builds a new view value, as a parent does whenever its body is evaluated.
        for _ in 0..<3 {
            controller.rootView = CountingView()
            controller.view.layoutIfNeeded()
        }

        XCTAssertEqual(CountingModel.created, 1)
        window.isHidden = true
    }
}
