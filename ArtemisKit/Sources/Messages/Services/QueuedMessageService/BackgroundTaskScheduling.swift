//
//  BackgroundTaskScheduling.swift
//  ArtemisKit
//

import BackgroundTasks
import Foundation
import UIKit

/// The parts of `BGTaskScheduler` and `UIApplication` that background sending uses. Protocols, so that tests see what
/// is scheduled instead of the system.
@MainActor
protocol BackgroundTaskScheduling {
    func register(identifier: String, launchHandler: @escaping @MainActor (BackgroundProcessingTask) -> Void)
    func submitProcessingTask(identifier: String) throws
    /// Asks for time to finish work in the background; `expiration` runs when it ends. Returns `nil` if refused.
    func beginBackgroundTask(expiration: @escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier?
    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier)
}

/// A background task that the system started.
@MainActor
protocol BackgroundProcessingTask: AnyObject {
    var expirationHandler: (() -> Void)? { get set }
    func setTaskCompleted(success: Bool)
}

extension BGProcessingTask: BackgroundProcessingTask {}
