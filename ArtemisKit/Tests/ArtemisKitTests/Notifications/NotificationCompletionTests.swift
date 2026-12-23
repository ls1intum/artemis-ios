import UserNotifications
import XCTest
@testable import Notifications

/// The notification service extension must hand iOS exactly one content: missing metadata used to leave the
/// handler uncalled until expiry, and expiry used to deliver the untouched original.
final class NotificationCompletionTests: XCTestCase {

    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var delivered: [UNNotificationContent] = []

        func record(_ content: UNNotificationContent) {
            lock.withLock { delivered.append(content) }
        }

        var contents: [UNNotificationContent] {
            lock.withLock { delivered }
        }
    }

    private func content(_ body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.body = body
        return content
    }

    func testCompletesWithOriginalWhenNothingWasPublished() {
        let recorder = Recorder()
        let completion = NotificationCompletion(original: content("original"), contentHandler: recorder.record)
        completion.complete()
        XCTAssertEqual(recorder.contents.map(\.body), ["original"])
    }

    func testCompletesWithGivenContent() {
        let recorder = Recorder()
        let completion = NotificationCompletion(original: content("original"), contentHandler: recorder.record)
        completion.complete(with: content("final"))
        XCTAssertEqual(recorder.contents.map(\.body), ["final"])
    }

    func testExpiryDeliversLatestPublishedContent() {
        let recorder = Recorder()
        let completion = NotificationCompletion(original: content("original"), contentHandler: recorder.record)
        completion.update(content("decrypted"))
        completion.complete()
        XCTAssertEqual(recorder.contents.map(\.body), ["decrypted"])
    }

    func testRepublishingTheSameObjectReplacesTheSnapshot() {
        let recorder = Recorder()
        let completion = NotificationCompletion(original: content("original"), contentHandler: recorder.record)
        let working = content("decrypted")
        completion.update(working)
        working.body = "with communication info"
        completion.update(working)
        completion.complete()
        XCTAssertEqual(recorder.contents.map(\.body), ["with communication info"])
    }

    /// A preparation that went on after the expiry removed the notification that had replaced this one.
    func testReplacedNotificationsAreRemovedOnlyWithTheDelivery() {
        let replaced = Locked<[Set<String>]>([])
        let completion = NotificationCompletion(original: content("original"),
                                                willDeliver: { content, identifiers in
                                                    replaced.value.append(identifiers)
                                                    return content
                                                },
                                                contentHandler: Recorder().record)
        completion.update(content("merged"), replacing: ["first"])
        completion.update(content("merged"), replacing: ["second"])
        XCTAssertEqual(replaced.value, [])

        completion.complete()
        completion.update(content("late"), replacing: ["third"])
        completion.complete(with: content("late"))

        XCTAssertEqual(replaced.value, [["first", "second"]])
    }

    /// The text of an account appeared although the user logged out while its picture was loaded.
    func testDeliversTheOriginalWhenTheLoginEndedMeanwhile() {
        for finish in [{ $0.complete(with: self.content("final")) }, { $0.complete() }] as [(NotificationCompletion) -> Void] {
            let recorder = Recorder()
            let isLoggedIn = Locked(true)
            let completion = NotificationCompletion(original: content("original"),
                                                    mayDeliver: { _ in isLoggedIn.value },
                                                    contentHandler: recorder.record)
            completion.update(content("decrypted"))
            isLoggedIn.value = false

            finish(completion)

            XCTAssertEqual(recorder.contents.map(\.body), ["original"])
        }
    }

    func testExpiryAfterCompletionDoesNothing() {
        let recorder = Recorder()
        let completion = NotificationCompletion(original: content("original"), contentHandler: recorder.record)
        completion.complete(with: content("final"))
        completion.complete()
        XCTAssertEqual(recorder.contents.map(\.body), ["final"])
    }

    func testUpdateAfterCompletionIsIgnored() {
        let recorder = Recorder()
        let completion = NotificationCompletion(original: content("original"), contentHandler: recorder.record)
        completion.complete()
        completion.update(content("late"))
        completion.complete()
        XCTAssertEqual(recorder.contents.map(\.body), ["original"])
    }

    func testMutatingPublishedContentDoesNotChangeDelivery() {
        let recorder = Recorder()
        let completion = NotificationCompletion(original: content("original"), contentHandler: recorder.record)
        let published = content("published")
        completion.update(published)
        published.body = "changed afterwards"
        completion.complete()
        XCTAssertEqual(recorder.contents.map(\.body), ["published"])
    }

    func testConcurrentCompletionsDeliverOnce() async {
        let recorder = Recorder()
        let completion = NotificationCompletion(original: content("original"), contentHandler: recorder.record)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<200 {
                group.addTask {
                    if index.isMultiple(of: 2) {
                        completion.complete()
                    } else {
                        completion.complete(with: UNNotificationContent())
                    }
                }
            }
        }
        XCTAssertEqual(recorder.contents.count, 1)
    }
}
