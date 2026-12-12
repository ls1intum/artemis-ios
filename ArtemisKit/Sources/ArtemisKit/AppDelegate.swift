//
//  AppDelegate.swift
//  Artemis
//
//  Created by Sven Andabaka on 16.02.23.
//  Copyright © 2023 orgName. All rights reserved.
//

import Foundation
import UIKit
import UserNotifications
import UserStore
import PushNotifications
import Messages
import Navigation
import Common

public class AppDelegate: UIResponder, UIApplicationDelegate {

    public func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        registerForPushNotifications()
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

    public func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        UserSessionFactory.shared.saveNotificationDeviceConfiguration(token: nil, encryptionKey: nil, skippedNotifications: true)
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

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.identifier == LocalNotificationIdentifiers.sessionExpired {
            UserSessionFactory.shared.setTokenExpired(expired: true)
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        }
        completionHandler([.banner, .badge, .sound])
    }

    /// UserNotifications does not promise to call this on the main actor, so only the response is read here.
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Self.handOff(action: Self.notificationAction(for: response),
                     targetURL: PushNotificationResponseHandler.getTarget(userInfo: response.notification.request.content.userInfo),
                     completionHandler: completionHandler)
    }

    /// Runs the action of a tapped notification or opens its target on the main actor, and only then calls
    /// `completionHandler`, exactly once. `deeplinkHandler` is `nil` for the shared one, which only the main actor can read.
    nonisolated static func handOff(
        action: NotificationAction?,
        targetURL: String?,
        deeplinkHandler: DeeplinkHandler? = nil,
        completionHandler: @escaping () -> Void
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
    nonisolated private static func notificationAction(for response: UNNotificationResponse) -> NotificationAction? {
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
        case PushNotificationActionIdentifiers.muteChannel:
            return .muteChannel(info: communicationInfo)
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
