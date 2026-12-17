//
//  QueuedMessageSending.swift
//  ArtemisKit
//

import Foundation

/// The hooks of the app life cycle that send queued messages and replies, also in the background.
public enum QueuedMessageSending {
    @MainActor private static var live: QueuedMessageBackgroundSending {
        QueuedMessageBackgroundSending(service: { QueuedMessageServiceFactory.shared }, scheduler: SystemBackgroundTaskScheduling())
    }

    /// Reconnects the background session, registers the background task and sends what is due. Call at launch.
    @MainActor
    public static func applicationDidFinishLaunching() {
        // Created now, so the uploads of an earlier launch are handed to the sender as soon as the system reports them.
        _ = QueuedMessageServiceFactory.shared
        live.applicationDidFinishLaunching()
    }

    @MainActor
    public static func sceneDidBecomeActive() {
        live.sceneDidBecomeActive()
    }

    @MainActor
    public static func applicationDidEnterBackground() {
        live.applicationDidEnterBackground()
    }

    /// Takes the system's handler for the events of the background session of queued messages. Returns `false` for
    /// another session.
    @MainActor
    public static func handleEventsForBackgroundURLSession(
        identifier: String,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) -> Bool {
        guard identifier == QueuedMessageServiceImpl.backgroundSessionIdentifier else {
            return false
        }
        QueuedMessageServiceFactory.uploader.handleEvents(completionHandler: completionHandler)
        return true
    }
}
