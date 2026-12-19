import UIKit
import XCTest
@testable import Messages

/// Queued messages are sent when the app moves to the background, and a background processing task is the safety
/// net for those that have no upload yet. The system's time and tasks are ended exactly once.
@MainActor
final class QueuedMessageBackgroundSendingTests: XCTestCase {
    func testMovingToTheBackgroundSchedulesTheSafetyNetFirstAndSends() async throws {
        let service = QueuedMessageServiceSpy()
        service.hasPending = true
        let scheduler = SchedulerFake()
        let sending = QueuedMessageBackgroundSending(service: { service }, scheduler: scheduler)

        sending.applicationDidEnterBackground()

        XCTAssertEqual(scheduler.submissions, 1, "The safety net is scheduled before anything waits")
        try await poll { scheduler.endedTasks.count == 1 }
        XCTAssertEqual(service.dispatches, 1)
    }

    func testNoSafetyNetWithoutQueuedMessages() async throws {
        let service = QueuedMessageServiceSpy()
        let scheduler = SchedulerFake()
        let sending = QueuedMessageBackgroundSending(service: { service }, scheduler: scheduler)

        sending.applicationDidEnterBackground()
        try await poll { scheduler.endedTasks.count == 1 }

        XCTAssertEqual(scheduler.submissions, 0)
    }

    func testTheBackgroundTimeEndsOnceWhenItExpires() async throws {
        let service = QueuedMessageServiceSpy()
        let scheduler = SchedulerFake()
        let sending = QueuedMessageBackgroundSending(service: { service }, scheduler: scheduler)

        sending.applicationDidEnterBackground()
        scheduler.expire()
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(scheduler.endedTasks.count, 1)
    }

    func testTheProcessingTaskSendsAndCompletesOnce() async throws {
        let service = QueuedMessageServiceSpy()
        let scheduler = SchedulerFake()
        let sending = QueuedMessageBackgroundSending(service: { service }, scheduler: scheduler)
        sending.applicationDidFinishLaunching()
        let task = ProcessingTaskFake()

        try XCTUnwrap(scheduler.launchHandler)(task)
        try await poll { task.completions.count == 1 }
        task.expirationHandler?()
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(task.completions, [true])
        XCTAssertGreaterThanOrEqual(service.dispatches, 1)
        XCTAssertEqual(scheduler.submissions, 0)
    }

    func testTheProcessingTaskSchedulesItselfAgainWhileMessagesWait() async throws {
        let service = QueuedMessageServiceSpy()
        service.hasPending = true
        let scheduler = SchedulerFake()
        let sending = QueuedMessageBackgroundSending(service: { service }, scheduler: scheduler)
        sending.applicationDidFinishLaunching()
        let task = ProcessingTaskFake()

        try XCTUnwrap(scheduler.launchHandler)(task)
        try await poll { task.completions.count == 1 }

        XCTAssertEqual(scheduler.submissions, 1)
    }

    private func poll(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition())
    }
}

@MainActor
private final class SchedulerFake: BackgroundTaskScheduling {
    private(set) var launchHandler: (@MainActor (BackgroundProcessingTask) -> Void)?
    private(set) var submissions = 0
    private(set) var endedTasks: [UIBackgroundTaskIdentifier] = []
    private var expiration: (@MainActor @Sendable () -> Void)?

    func register(identifier: String, launchHandler: @escaping @MainActor (BackgroundProcessingTask) -> Void) {
        self.launchHandler = launchHandler
    }

    func submitProcessingTask(identifier: String) throws {
        submissions += 1
    }

    func beginBackgroundTask(expiration: @escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier? {
        self.expiration = expiration
        return UIBackgroundTaskIdentifier(rawValue: 1)
    }

    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        endedTasks.append(identifier)
    }

    func expire() {
        expiration?()
    }
}

@MainActor
private final class ProcessingTaskFake: BackgroundProcessingTask {
    var expirationHandler: (() -> Void)?
    private(set) var completions: [Bool] = []

    func setTaskCompleted(success: Bool) {
        completions.append(success)
    }
}
