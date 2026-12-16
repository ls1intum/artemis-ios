import SwiftUI
import XCTest

/// `OpenURLAction.Result` is not `Equatable`, so tests compare the kind of result that its description names.
enum OpenURLResultKind: Equatable {
    case handled
    case discarded
    case systemAction

    /// Fails the test if the description names none of the kinds, so a changed description cannot pass unnoticed.
    init?(_ result: OpenURLAction.Result, file: StaticString = #filePath, line: UInt = #line) {
        let description = String(describing: result)
        if description.contains(".handled") {
            self = .handled
        } else if description.contains(".discarded") {
            self = .discarded
        } else if description.contains(".systemAction") {
            self = .systemAction
        } else {
            XCTFail("Unknown kind of result: \(description)", file: file, line: line)
            return nil
        }
    }
}
