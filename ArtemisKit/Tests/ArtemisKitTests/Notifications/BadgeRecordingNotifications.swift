import Foundation
import Notifications
import UserNotifications

/// Delivered notifications of a test, which record every badge that is set.
///
/// `@unchecked Sendable` because the mutable state is only accessed under the lock.
final class BadgeRecordingNotifications: DeliveredNotifications, @unchecked Sendable {

    private let lock = NSLock()
    private var delivered: [UNNotificationRequest]
    private var removedIdentifiers: [String] = []
    private var badgeCounts: [Int] = []
    private let badgeContinuation: AsyncStream<Int>.Continuation
    /// Every badge that is set, in order, so that a test can wait for one set by a task it does not control.
    let badges: AsyncStream<Int>
    /// Whether removed notifications stay listed, as they may in Notification Center right after the removal.
    private let keepsRemovedListed: Bool

    init(delivered: [UNNotificationRequest], keepsRemovedListed: Bool = false) {
        self.delivered = delivered
        self.keepsRemovedListed = keepsRemovedListed
        (badges, badgeContinuation) = AsyncStream.makeStream()
    }

    var removed: [String] {
        lock.withLock { removedIdentifiers }
    }

    var setBadges: [Int] {
        lock.withLock { badgeCounts }
    }

    func deliveredRequests() async -> [UNNotificationRequest] {
        lock.withLock { delivered }
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        lock.withLock {
            removedIdentifiers += identifiers
            if !keepsRemovedListed {
                delivered.removeAll { identifiers.contains($0.identifier) }
            }
        }
    }

    func add(_ request: UNNotificationRequest) async throws {
        lock.withLock {
            delivered.removeAll { $0.identifier == request.identifier }
            delivered.append(request)
        }
    }

    func setBadgeCount(_ newBadgeCount: Int) async throws {
        lock.withLock { badgeCounts.append(newBadgeCount) }
        badgeContinuation.yield(newBadgeCount)
    }

    /// A message notification of conversation `channelId`.
    static func message(_ identifier: String, channelId: Int = 7) -> UNNotificationRequest {
        let json = """
        {"author":"A","channel":"C","course":"K","userId":1,"courseId":3,"channelId":\(channelId),"messageId":40,\
        "messageContent":"text","isReply":false}
        """
        let content = UNMutableNotificationContent()
        // The core modules keep this userInfo key internal; "communicationInfo" is the key they store the info under.
        content.userInfo = ["communicationInfo": Data(json.utf8)]
        return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }

    /// The notification of an update in course 3 that is of no use after `dueDate`.
    static func courseUpdate(_ identifier: String, dueDate: Date? = nil) -> UNNotificationRequest {
        let dueDateField = dueDate.map { ",\"dueDate\":\($0.timeIntervalSinceReferenceDate)" } ?? ""
        let content = UNMutableNotificationContent()
        // The core modules keep this userInfo key internal; "courseUpdateInfo" is the key they store the info under.
        content.userInfo = [
            "target": "courses/3/exercises/5",
            "courseUpdateInfo": Data("{\"courseId\":3\(dueDateField)}".utf8)
        ]
        return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }

    /// A notification that is not about a message, such as the session expiry reminder.
    static func other(_ identifier: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.userInfo = ["target": "courses/3/exercises/5"]
        return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }
}
