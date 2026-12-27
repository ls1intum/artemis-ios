//
//  SystemBackgroundTaskScheduling.swift
//  ArtemisKit
//

import BackgroundTasks
import Common
import Foundation
import SwiftyBeaver
import UIKit

/// Schedules with `BGTaskScheduler` and asks `UIApplication` for background time.
struct SystemBackgroundTaskScheduling: BackgroundTaskScheduling {
    func register(identifier: String, launchHandler: @escaping @MainActor (BackgroundProcessingTask) -> Void) {
        let isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            guard let task = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            MainActor.assumeIsolated {
                launchHandler(task)
            }
        }
        if !isRegistered {
            log.error("Could not register the background task \(identifier)")
        }
    }

    func submitProcessingTask(identifier: String) throws {
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        try BGTaskScheduler.shared.submit(request)
    }

    func beginBackgroundTask(expiration: @escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier? {
        let identifier = UIApplication.shared.beginBackgroundTask(withName: "Send queued messages", expirationHandler: expiration)
        return identifier == .invalid ? nil : identifier
    }

    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        UIApplication.shared.endBackgroundTask(identifier)
    }
}
