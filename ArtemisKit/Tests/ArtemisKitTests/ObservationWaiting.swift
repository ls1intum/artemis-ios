import Observation
import XCTest

extension XCTestCase {
    /// Returns when `condition` is true, which is checked again whenever an `@Observable` value that it reads changes.
    /// Fails after `timeout` seconds, so a broken update does not hang the suite.
    @MainActor
    func waitUntil(_ description: String,
                   timeout: TimeInterval = 5,
                   _ condition: @escaping @MainActor @Sendable () -> Bool) async {
        let reached = expectation(description: description)
        let watcher = Task {
            for await isTrue in Observations({ condition() }) where isTrue {
                reached.fulfill()
                return
            }
        }
        await fulfillment(of: [reached], timeout: timeout)
        watcher.cancel()
    }
}
