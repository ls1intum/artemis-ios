//
//  AppDelegate.swift
//  Artemis
//
//  Created by Sven Andabaka on 16.02.23.
//  Copyright © 2023 orgName. All rights reserved.
//

import Foundation
import RswiftResources
import SwiftyBeaver
import UIKit
import UserNotifications
import UserStore
import PushNotifications
import Messages
import Navigation
import Common

public class AppDelegate: UIResponder, UIApplicationDelegate {

    var pushRegistrationSession: PushRegistrationSession = UserSessionFactory.shared
    /// Registers work that runs when a login session ends. Replaceable so that tests see what is registered.
    var addSessionEndHandler: (@escaping @MainActor @Sendable (UUID) -> Void) -> Void = UserSessionFactory.shared.addSessionEndHandler
    /// Removes the local data of a login session that ended. Replaceable so that tests see what is removed.
    var removeSessionData: @MainActor @Sendable (UUID) -> Void = { MessagesSessionData.removeData(ofEndedSession: $0) }
    /// Registers the app for notifications at launch. Replaceable so that tests leave the notification center alone.
    lazy var registerForNotifications: () -> Void = { [weak self] in self?.registerForPushNotifications() }

    public func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        registerForNotifications()
        // Registered at launch, before any session of this process can end, so the drafts and queued messages of an
        // account never reach the next one.
        addSessionEndHandler(removeSessionData)
        return true
    }

    public func applicationDidEnterBackground(_ application: UIApplication) {
        UNUserNotificationCenter.current().setBadgeCount(0)
        // Save JWT Token to keychain for usage in app extensions
        let userSession = UserSessionFactory.shared
        let domain = userSession.institution?.baseURL?.absoluteString ?? ""
        let cookie = URLSession.shared.configuration.httpCookieStorage?.cookies?.first {
            $0.name == "jwt" && domain.contains($0.domain)
        }
        if let cookie {
            UserSessionFactory.shared.saveToken(cookie.value)
        }
    }

    private func registerForPushNotifications() {
        UNUserNotificationCenter.current().delegate = self
        PushNotificationHandler.registerNotificationCategories()
    }
}

// MARK: Extension for Push Notifications
extension AppDelegate: UNUserNotificationCenterDelegate {
    public func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Task {
            _ = await PushNotificationServiceFactory.shared.register(deviceToken: String(deviceToken: deviceToken))
            PushNotificationHandler.scheduleNotificationForSessionExpired()
        }
        log.info("Device Token: \(String(deviceToken: deviceToken))")
    }

    /// Reports the failure and keeps the configuration. Marking it as skipped would read as the user's opt-out and stop
    /// every later attempt, and dropping its key would leave a registration the server still uses without its key.
    /// The system's description of the error is technical, so the user sees our message and the log keeps the error.
    public func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        pushRegistrationSession.notificationSetupError = UserFacingError(title: R.string.localizable.pushNotificationRegistrationFailed())
        log.error("Did Fail To Register For Remote Notifications With Error: \(error)")
    }

    // important to set the 'content_available' field, otherwise the method wont be called in the background
    public func application(
        _ application: UIApplication,
        didReceiveRemoteNotification payload: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        log.debug(payload)

        defer {
            completionHandler(.newData)
        }

        guard let payloadString = payload["payload"] as? String,
              let initVector = payload["iv"] as? String else {
            return
        }

        PushNotificationHandler.handle(payload: payloadString, iv: initVector)
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.identifier == LocalNotificationIdentifiers.sessionExpired {
            UserSessionFactory.shared.setTokenExpired(expired: true)
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        }
        // A restored notification only returns to the list; everything else is hidden while the user sees its message.
        let presentation = NotificationMessageResponseHandler.foregroundPresentation(of: notification.request)
        guard presentation.contains(.banner) else {
            completionHandler(presentation)
            return
        }
        // Only the main actor knows what is on screen, so it gives the answer.
        nonisolated(unsafe) let userInfo = notification.request.content.userInfo
        Task { @MainActor in
            completionHandler(NotificationPresentation.options(for: userInfo, isShowing: { DeeplinkHandler.shared.isShowing($0) }))
        }
    }

    /// UserNotifications does not promise to call this on the main actor, so everything but the target of the link is
    /// left to the hop to the main actor below.
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let targetURL = PushNotificationResponseHandler.getTarget(userInfo: response.notification.request.content.userInfo)
        // The action reads the login session, which belongs to the main actor, so it is built there.
        nonisolated(unsafe) let response = response
        Task { @MainActor in
            Self.handOff(action: Self.notificationAction(for: response), targetURL: targetURL, completionHandler: completionHandler)
        }
    }

    /// Runs the action of a tapped notification or opens its target on the main actor, and only then calls
    /// `completionHandler`, exactly once. `deeplinkHandler` is `nil` for the shared one, which only the main actor can read.
    nonisolated static func handOff(
        action: NotificationAction?,
        targetURL: String?,
        deeplinkHandler: DeeplinkHandler? = nil,
        completionHandler: @escaping @Sendable () -> Void
    ) {
        Task { @MainActor in
            if let action {
                NotificationActionOperation.run(action) {
                    log.info("Handled notification action. Not opening deep link.")
                    completionHandler()
                }
                return
            }

            guard let targetURL else {
                log.error("Could not handle click on push notification!")
                completionHandler()
                return
            }

            (deeplinkHandler ?? .shared).receive(path: targetURL)
            // Badge values belong to delivered notification content; opening a notification
            // does not create another unread notification.
            completionHandler()
        }
    }

    /// The action a notification response asks for, or `nil` if the response should open its deep link.
    @MainActor
    private static func notificationAction(for response: UNNotificationResponse) -> NotificationAction? {
        let userInfo = response.notification.request.content.userInfo
        guard let communicationInfo = PushNotificationResponseHandler.getCommunicationInfo(userInfo: userInfo) else {
            return nil
        }

        switch response.actionIdentifier {
        case PushNotificationActionIdentifiers.reply:
            guard let textResponse = response as? UNTextInputNotificationResponse else {
                return nil
            }
            return .reply(responseText: textResponse.userText, info: communicationInfo, userInfo: userInfo)
        case PushNotificationActionIdentifiers.markAsRead:
            return .markAsRead(info: communicationInfo, request: response.notification.request)
        case PushNotificationActionIdentifiers.muteChannel:
            return .muteChannel(info: communicationInfo, request: response.notification.request)
        case PushNotificationActionIdentifiers.saveMessage:
            return .saveMessage(info: communicationInfo)
        default:
            return nil
        }
    }
}

// Define initializer
private extension String {
    init(deviceToken: Data) {
        self = deviceToken.map { String(format: "%.2hhx", $0) }.joined()
    }
}
