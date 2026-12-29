//
//  RefreshedWithParent.swift
//  ArtemisKit
//

import SwiftUI

/// Updates a view whenever its parent does. SwiftUI skips a view whose values are equal to the ones before, but an
/// `Exercise` is equal to another state of itself with other participations, so its status would stay outdated.
@propertyWrapper
struct RefreshedWithParent<Value> {
    private final class Storage {
        let value: Value

        init(_ value: Value) {
            self.value = value
        }
    }

    /// A new reference for each new value, as SwiftUI compares references by their identity.
    private let storage: Storage

    var wrappedValue: Value {
        storage.value
    }

    init(wrappedValue: Value) {
        storage = Storage(wrappedValue)
    }
}
