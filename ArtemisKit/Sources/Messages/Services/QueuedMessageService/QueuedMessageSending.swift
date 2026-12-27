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

    /// Registers the background task and sends what is due. Call at launch.
    @MainActor
    public static func applicationDidFinishLaunching() {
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
}
