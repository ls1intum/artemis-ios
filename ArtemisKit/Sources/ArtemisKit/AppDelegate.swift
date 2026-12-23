//
//  AppDelegate.swift
//  Artemis
//
//  Created by Sven Andabaka on 16.02.23.
//  Copyright © 2023 orgName. All rights reserved.
//

import Foundation
import SwiftyBeaver
import UIKit
import UserNotifications
import UserStore
import PushNotifications
import Messages
import Navigation
import Notifications
import Common

public class AppDelegate: UIResponder, UIApplicationDelegate {

    var pushRegistrationSession: PushRegistrationSession = UserSessionFactory.shared
    /// Registers work that runs when a login session ends. Replaceable so that tests see what is registered.
    var addSessionEndHandler: (@escaping @MainActor @Sendable (UUID) -> Void) -> Void = UserSessionFactory.shared.addSessionEndHandler
    /// Removes the local data of a login session that ended. Replaceable so that tests see what is removed.
    var removeSessionData: @MainActor @Sendable (UUID) -> Void = { MessagesSessionData.removeData(ofEndedSession: $0) }
    /// Starts sending queued messages at launch. Replaceable so that tests leave the background task
    /// scheduler alone.
    var startQueuedMessageSending: () -> Void = { QueuedMessageSending.applicationDidFinishLaunching() }
    /// Keeps sending queued messages while the app enters the background. Replaceable for the same reason.
    var continueQueuedMessageSendingInBackground: () -> Void = { QueuedMessageSending.applicationDidEnterBackground() }
    /// Registers the app for notifications at launch. Replaceable so that tests leave the notification center alone.
    lazy var registerForNotifications: () -> Void = { [weak self] in self?.registerForPushNotifications() }
    /// The login session that notifications are checked against. Replaceable so that tests use a session of their own.
    var notificationSession: NotificationGateSession = UserSessionFactory.shared
    /// The app icon badge. Replaceable so that tests use notifications of their own.
    var notificationBadge = NotificationBadge()
    /// Removes delivered notifications by identifier. Replaceable so that tests see what is removed.
    lazy var removeDeliveredNotifications: ([String]) -> Void = { [weak self] identifiers in
        guard let badge = self?.notificationBadge else {
            return
        }
        Task { await badge.remove(identifiers) }
    }

    public func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        registerForNotifications()
        // Registered at launch, before any session of this process can end, so the drafts and queued messages of an
        // account never reach the next one.
        addSessionEndHandler(removeSessionData)
        startQueuedMessageSending()
        return true
    }

    public func applicationDidEnterBackground(_ application: UIApplication) {
        continueQueuedMessageSendingInBackground()
        // The user may have cleared notifications in Notification Center, which the badge would still count.
        let badge = notificationBadge
        Task { await badge.update() }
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
        PushNotificationHandler.registerNotificationCategories(includingCourseActions: true)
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
        pushRegistrationSession.notificationSetupError = UserFacingError(title: String(localized: .pushNotificationRegistrationFailed))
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
        // The check reads the login session, which belongs to the main actor, so it runs there.
        nonisolated(unsafe) let request = notification.request
        Task { @MainActor in
            completionHandler(self.foregroundPresentation(of: request))
        }
    }

    /// How a notification that arrives in the foreground is shown. A notification of an ended session, such as its
    /// session-expired reminder, is not shown and must not end the next session.
    func foregroundPresentation(of request: UNNotificationRequest) -> UNNotificationPresentationOptions {
        guard let sessionID = currentSession(of: request) else {
            return []
        }
        if request.identifier == LocalNotificationIdentifiers.sessionExpired {
            // Only the session of the reminder expires, so a login that began since the check stays.
            notificationSession.performIfCurrent(sessionID) { notificationSession.setTokenExpired(expired: true) }
            _ = notificationSession.endSession(ifCurrent: sessionID)
        }
        // A restored notification only returns to the list; everything else is hidden while the user sees its message.
        let presentation = NotificationMessageResponseHandler.foregroundPresentation(of: request)
        guard presentation.contains(.banner) else {
            return presentation
        }
        return NotificationPresentation.options(for: request.content.userInfo, isShowing: { DeeplinkHandler.shared.isShowing($0) })
    }

    /// UserNotifications does not promise to call this on the main actor, so everything but the target of the link is
    /// left to the hop to the main actor below.
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let targetURL = Self.targetURL(of: response.notification.request, actionIdentifier: response.actionIdentifier)
        // The action reads the login session, which belongs to the main actor, so it is built there.
        nonisolated(unsafe) let response = response
        Task { @MainActor in
            self.handleResponse(to: response.notification.request,
                                targetURL: targetURL,
                                action: { self.notificationAction(for: response, sessionID: $0) },
                                completionHandler: completionHandler)
        }
    }

    /// The path that a response to the notification `request` opens, unless it runs an action in the background.
    nonisolated static func targetURL(of request: UNNotificationRequest, actionIdentifier: String) -> String? {
        let userInfo = request.content.userInfo
        if actionIdentifier == PushNotificationActionIdentifiers.openCourse,
           let info = PushNotificationResponseHandler.getCourseUpdateInfo(userInfo: userInfo) {
            return info.coursePath
        }
        return PushNotificationResponseHandler.getTarget(userInfo: userInfo)
    }

    /// Runs the action of a response to the notification `request`, or opens `targetURL`. A tap or an action on a
    /// notification of an ended session would act as the next account, so it only removes the notification.
    func handleResponse(to request: UNNotificationRequest,
                        targetURL: String?,
                        action: (UUID) -> NotificationAction?,
                        completionHandler: @escaping @Sendable () -> Void) {
        guard let sessionID = currentSession(of: request) else {
            completionHandler()
            return
        }
        Self.handOff(action: action(sessionID), targetURL: targetURL, completionHandler: completionHandler)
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

    /// The login session that the notification `request` belongs to, read in one step with the check that it is the
    /// current one, or `nil` if it belongs to none that lasts. Such a notification is removed, because acting on it
    /// would act as the next account.
    func currentSession(of request: UNNotificationRequest) -> UUID? {
        let sessionID = notificationSession.sessionID
        let belongs = notificationSession.performIfCurrent(sessionID) {
            notificationSession.belongsToCurrentSession(userInfo: request.content.userInfo)
        }
        guard belongs == true else {
            removeDeliveredNotifications([request.identifier])
            return nil
        }
        return sessionID
    }

    /// The action a notification response asks for, or `nil` if the response should open its deep link.
    private func notificationAction(for response: UNNotificationResponse, sessionID: UUID) -> NotificationAction? {
        let userInfo = response.notification.request.content.userInfo
        guard let communicationInfo = PushNotificationResponseHandler.getCommunicationInfo(userInfo: userInfo) else {
            return courseUpdateAction(for: response.notification.request, actionIdentifier: response.actionIdentifier, sessionID: sessionID)
        }

        switch response.actionIdentifier {
        case PushNotificationActionIdentifiers.reply:
            guard let textResponse = response as? UNTextInputNotificationResponse else {
                return nil
            }
            return .reply(responseText: textResponse.userText, info: communicationInfo, userInfo: userInfo, sessionID: sessionID)
        case PushNotificationActionIdentifiers.markAsRead:
            return .markAsRead(info: communicationInfo, request: response.notification.request, sessionID: sessionID)
        case PushNotificationActionIdentifiers.muteChannel:
            return .muteChannel(info: communicationInfo, request: response.notification.request, sessionID: sessionID)
        case PushNotificationActionIdentifiers.saveMessage:
            return .saveMessage(info: communicationInfo, sessionID: sessionID)
        default:
            return nil
        }
    }

    /// The action of a response to a course update, or `nil` if the response should open a deep link.
    func courseUpdateAction(for request: UNNotificationRequest, actionIdentifier: String, sessionID: UUID) -> NotificationAction? {
        guard actionIdentifier == PushNotificationActionIdentifiers.markAsRead,
              PushNotificationResponseHandler.getCourseUpdateInfo(userInfo: request.content.userInfo) != nil else {
            return nil
        }
        let badge = notificationBadge
        let identifier = request.identifier
        return .removeNotification(sessionID: sessionID) { await badge.remove([identifier]) }
    }
}

// Define initializer
private extension String {
    init(deviceToken: Data) {
        self = deviceToken.map { String(format: "%.2hhx", $0) }.joined()
    }
}
