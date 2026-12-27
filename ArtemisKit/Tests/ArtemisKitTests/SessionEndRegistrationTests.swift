import UIKit
import XCTest
@testable import ArtemisKit

/// Nothing removed the drafts and queued messages of a login session when it ended, so the next account saw and
/// sent them.
@MainActor
final class SessionEndRegistrationTests: XCTestCase {
    func testLaunchRegistersTheRemovalOfTheDataOfAnEndedSession() {
        let delegate = AppDelegate()
        var handlers: [@MainActor @Sendable (UUID) -> Void] = []
        let removals = Removals()
        delegate.addSessionEndHandler = { handlers.append($0) }
        delegate.removeSessionData = { removals.sessionIDs.append($0) }
        // The notification center is shared with every other test.
        delegate.registerForNotifications = {}
        delegate.startQueuedMessageSending = {}
        let endedSessionID = UUID()

        _ = delegate.application(UIApplication.shared, didFinishLaunchingWithOptions: nil)
        handlers.forEach { $0(endedSessionID) }

        XCTAssertEqual(removals.sessionIDs, [endedSessionID])
    }
}

@MainActor
private final class Removals {
    var sessionIDs: [UUID] = []
}
