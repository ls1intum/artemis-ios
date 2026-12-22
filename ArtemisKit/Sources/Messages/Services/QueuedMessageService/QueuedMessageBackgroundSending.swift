//
//  QueuedMessageBackgroundSending.swift
//  ArtemisKit
//

import Common
import Foundation
import SwiftyBeaver
import UIKit

/// Sends queued messages along the life cycle of the app: at launch, when it becomes active, for the short time that
/// the system grants after it moved to the background, and in a background processing task that the system runs when
/// there is a connection. Nothing is sent while the app is suspended.
@MainActor
struct QueuedMessageBackgroundSending {
    static let taskIdentifier = "\(Bundle.main.bundleIdentifier ?? "de.tum.cit.ase.artemis").send-queued-messages"

    let service: @MainActor () -> QueuedMessageService
    let scheduler: BackgroundTaskScheduling
    var isInBackground: @MainActor () -> Bool = { UIApplication.shared.applicationState == .background }
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    func applicationDidFinishLaunching() {
        scheduler.register(identifier: Self.taskIdentifier) { task in
            handle(task)
        }
        Task {
            await service().dispatch()
        }
    }

    func sceneDidBecomeActive() {
        Task {
            await service().dispatch()
        }
    }

    /// The processing task is scheduled first, before anything waits, so it exists even if the background time ends at
    /// once.
    func applicationDidEnterBackground() {
        let service = service()
        if service.hasPendingMessages() {
            submitProcessingTask()
        }
        let backgroundTime = BackgroundTime(scheduler: scheduler)
        backgroundTime.identifier = scheduler.beginBackgroundTask {
            backgroundTime.work?.cancel()
            backgroundTime.end()
        }
        backgroundTime.work = Task {
            await sendPendingMessages()
            backgroundTime.end()
        }
    }

    func handle(_ task: BackgroundProcessingTask) {
        let completion = Completion(task: task)
        let work = Task {
            await sendPendingMessages()
            finish(completion, success: true)
        }
        task.expirationHandler = {
            Task { @MainActor in
                work.cancel()
                finish(completion, success: false)
            }
        }
    }

    /// Keeps the app running in the background while messages are being sent or wait for their next attempt, until the
    /// work is cancelled because the time is over. In the foreground the sender goes on without it.
    private func sendPendingMessages() async {
        await service().dispatch()
        while service().hasPendingMessages(), isInBackground(), !Task.isCancelled {
            try? await sleep(.seconds(1))
            await service().dispatch()
        }
    }

    /// Asks for another processing task while messages are left, and only then ends this one.
    private func finish(_ completion: Completion, success: Bool) {
        guard !completion.isCompleted else {
            return
        }
        if service().hasPendingMessages() {
            submitProcessingTask()
        }
        completion.complete(success: success)
    }

    private func submitProcessingTask() {
        do {
            try scheduler.submitProcessingTask(identifier: Self.taskIdentifier)
        } catch {
            log.error(error)
        }
    }

    /// Ends the background time exactly once, when the work is done or the time expires.
    @MainActor
    private final class BackgroundTime {
        var identifier: UIBackgroundTaskIdentifier?
        var work: Task<Void, Never>?
        private let scheduler: BackgroundTaskScheduling

        init(scheduler: BackgroundTaskScheduling) {
            self.scheduler = scheduler
        }

        func end() {
            if let identifier {
                scheduler.endBackgroundTask(identifier)
            }
            identifier = nil
        }
    }

    /// Completes a processing task exactly once, when its work is done or it expires.
    @MainActor
    private final class Completion {
        private var task: BackgroundProcessingTask?
        var isCompleted: Bool { task == nil }

        init(task: BackgroundProcessingTask) {
            self.task = task
        }

        func complete(success: Bool) {
            task?.setTaskCompleted(success: success)
            task = nil
        }
    }
}
