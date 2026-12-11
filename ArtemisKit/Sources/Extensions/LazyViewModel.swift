import Observation
import SwiftUI

/// Creates a model the first time it is read and keeps that one instance for the lifetime of the view.
///
/// A default value of `@State` (`@State private var model = Model()`) is evaluated once, but a model that needs
/// arguments from the view's initializer cannot use one. `@State` evaluates a model that the initializer assigns every
/// time the parent creates the view, so a model that loads data in its initializer would load it again on every
/// update of the parent. `@LazyViewModel` only runs the closure for the view that SwiftUI keeps, as `@StateObject` did.
@MainActor
final class LazyModelBox<Model: AnyObject> {
    private enum Content {
        case pending(() -> Model)
        case created(Model)
    }

    private var content: Content

    init(_ make: @escaping () -> Model) {
        content = .pending(make)
    }

    var value: Model {
        switch content {
        case .created(let model):
            return model
        case .pending(let make):
            let model = make()
            content = .created(model)
            return model
        }
    }

    /// Whether the model has been created yet.
    var isCreated: Bool {
        if case .created = content { return true }
        return false
    }
}

@MainActor
@propertyWrapper
public struct LazyViewModel<Model: AnyObject & Observable>: DynamicProperty {
    @State private var box: LazyModelBox<Model>

    public init(wrappedValue make: @autoclosure @escaping () -> Model) {
        _box = State(initialValue: LazyModelBox(make))
    }

    public var wrappedValue: Model {
        box.value
    }

    public var projectedValue: Bindable<Model> {
        Bindable(box.value)
    }
}
