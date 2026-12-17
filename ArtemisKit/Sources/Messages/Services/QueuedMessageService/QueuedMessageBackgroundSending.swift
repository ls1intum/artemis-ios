//
//  QueuedMessageBackgroundSending.swift
//  ArtemisKit
//

import Common
import Foundation
import SwiftyBeaver
import UIKit

/// Sends queued messages along the life cycle of the app: at launch, when it becomes active, when it moves to the
/// background, and in a background processing task that the system runs when there is a connection. The uploads
/// themselves continue while the app is suspended; the processing task is the safety net for messages that have none.
@MainActor
struct QueuedMessageBackgroundSending {
    static let taskIdentifier = "\(Bundle.main.bundleIdentifier ?? "de.tum.cit.ase.artemis").send-queued-messages"

    let service: @MainActor () -> QueuedMessageService
    let scheduler: BackgroundTaskScheduling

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

    /// The safety net is scheduled first, before anything waits, so it exists even if the background time ends at once.
    func applicationDidEnterBackground() {
        let service = service()
        if service.hasPendingMessages() {
            submitProcessingTask()
        }
        let backgroundTime = BackgroundTime(scheduler: scheduler)
        backgroundTime.identifier = scheduler.beginBackgroundTask {
            // Cancels the loads of messages without their request, which release them to be sent later.
            backgroundTime.work?.cancel()
            backgroundTime.end()
        }
        backgroundTime.work = Task {
            await service.dispatch()
            backgroundTime.end()
        }
    }

    func handle(_ task: BackgroundProcessingTask) {
        let completion = Completion(task: task)
        let work = Task {
            await service().dispatch()
            if service().hasPendingMessages() {
                submitProcessingTask()
            }
            completion.complete(success: true)
        }
        task.expirationHandler = {
            Task { @MainActor in
                work.cancel()
                completion.complete(success: false)
            }
        }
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

        init(task: BackgroundProcessingTask) {
            self.task = task
        }

        func complete(success: Bool) {
            task?.setTaskCompleted(success: success)
            task = nil
        }
    }
}
