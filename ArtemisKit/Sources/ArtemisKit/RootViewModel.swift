//
//  RootViewModel.swift
//  Artemis
//
//  Created by Sven Andabaka on 12.01.23.
//  Copyright © 2023 orgName. All rights reserved.
//

import APIClient
import Account
import Common
import Foundation
import Messages
import Navigation
import Notifications
import Observation
import PushNotifications
import ProfileInfo
import SwiftUI
import SharedServices
import SwiftyBeaver
import UserStore

@MainActor
@Observable
class RootViewModel {

    /// Whether the launch has checked the account. Only a login without a stored account waits for the check, because
    /// the screens need the account; every other launch shows its screen at once.
    var launchState = LaunchState.checking
    /// Why the last sign-out from the launch screen failed, if it did.
    var signOutError: UserFacingError?
    var isLoggedIn = false
    var didSetupNotifications = false
    var updateRequirement: UpdateRequirement = .upToDate

    /// Whether the content that links navigate to is shown.
    var isContentReady: Bool {
        launchState == .finished && isLoggedIn && didSetupNotifications
    }

    @ObservationIgnored private let userSession: RootViewModelSession
    @ObservationIgnored private let accountService: AccountService
    @ObservationIgnored private let deeplinkHandler: DeeplinkHandler
    private let removeNotifications: @MainActor () -> Void
    @ObservationIgnored private let sendQueuedMessages: @MainActor () -> Void
    @ObservationIgnored private let reconnectWebsocket: @MainActor () -> Void
    @ObservationIgnored private let removePastDueNotifications: @MainActor () -> Void
    @ObservationIgnored private let signOutOfSession: @MainActor (UUID?) async -> SignOutResult
    /// Counts the steps of the launch, so that the result of a check or a sign-out that a later step replaced is dropped.
    @ObservationIgnored private var launchStep = 0
    /// The check of the account or the sign-out that the launch screen waits for.
    @ObservationIgnored private(set) var launchTask: Task<Void, Never>?

    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    /// The values of the session that were last handled, so that a change of another value of the session is ignored.
    @ObservationIgnored private var handledSessionState: SessionState

    init(
        userSession: RootViewModelSession = UserSessionFactory.shared,
        accountService: AccountService = AccountServiceFactory.shared,
        deeplinkHandler: DeeplinkHandler? = nil,
        removeNotifications: @escaping @MainActor () -> Void = RootViewModel.removeAllNotifications,
        reconnectWebsocket: @escaping @MainActor () -> Void = { ArtemisStompClient.shared.reconnectNow() },
        sendQueuedMessages: @escaping @MainActor () -> Void = { QueuedMessageSending.sceneDidBecomeActive() },
        removePastDueNotifications: @escaping @MainActor () -> Void = { Task { await NotificationBadge().removePastDue() } },
        signOut: @escaping @MainActor (UUID?) async -> SignOutResult = { await SignOutService.shared.signOut(of: $0) }
    ) {
        self.userSession = userSession
        self.accountService = accountService
        // Default arguments are evaluated outside the main actor, so the shared handler is read here.
        self.deeplinkHandler = deeplinkHandler ?? .shared
        self.removeNotifications = removeNotifications
        self.reconnectWebsocket = reconnectWebsocket
        self.sendQueuedMessages = sendQueuedMessages
        self.removePastDueNotifications = removePastDueNotifications
        self.signOutOfSession = signOut
        self.handledSessionState = SessionState(userSession)

        start()
    }

    deinit {
        sessionTask?.cancel()
    }

    /// The websocket can wait up to 30 s for its next reconnect while the app was in the background, so it
    /// connects at once when the app becomes active again. Queued messages that wait for their next attempt are
    /// sent as well, and notifications of exercises that are due by now are removed.
    func sceneDidBecomeActive() {
        reconnectWebsocket()
        sendQueuedMessages()
        removePastDueNotifications()
        Task { await checkFeaturesAndUpdates() }
    }

    /// Performs a request to the server to ensure the client is compatible and check which features are available.
    func checkFeaturesAndUpdates(forceCheck: Bool = false) async {
        guard userSession.isLoggedIn else {
            return
        }

        await FeatureList.shared.checkAvailability(forceCheck: forceCheck)

        let versionString = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let currentVersion = AppVersion(versionString)

        let supportedVersions = FeatureList.shared.compatibleVersions?.ios
        if let min = supportedVersions?.min, currentVersion < AppVersion(min) {
            updateRequirement = .requiresUpdate(current: versionString, min: min)
        } else if let min = supportedVersions?.recommended, currentVersion < AppVersion(min) {
            updateRequirement = .recommendsUpdate
        } else {
            updateRequirement = .upToDate
        }
    }

    /// Checks the account again after the server could not be reached.
    func retryAccountCheck() {
        guard launchState == .failed else {
            return
        }
        signOutError = nil
        checkAccount()
    }

    /// Signs out from the launch screen, which the user cannot leave while the server cannot be reached.
    func signOut() {
        guard launchState == .failed else {
            return
        }
        let step = beginLaunchStep(.signingOut)
        let sessionID = userSession.sessionID
        signOutError = nil
        launchTask = Task {
            let result = await signOutOfSession(sessionID)
            // The end of the session may have finished the launch already.
            guard step == launchStep else {
                return
            }
            // Another login began meanwhile; its screens follow, whatever the sign-out of the earlier one reported.
            guard userSession.sessionID == sessionID else {
                finishLaunch()
                return
            }
            switch result {
            case .signedOut:
                finishLaunch()
            case .failed(let error):
                signOutError = error
                launchState = .failed
            }
        }
    }
}

enum LaunchState: Equatable {
    /// The account is being loaded, and the screens wait for it.
    case checking
    /// The account could not be loaded, so the screens cannot be shown yet.
    case failed
    /// The user signs out from the launch screen.
    case signingOut
    /// The launch screen is done; the login, the notification setup or the content follows.
    case finished
}

private extension RootViewModel {
    /// Links wait in the handler until the content that they navigate to is shown.
    /// Called after all values of a change are set, so that the handler never sees a mix of old and new values.
    func reportContentReadiness() {
        deeplinkHandler.setContentReady(isContentReady)
    }

    func start() {
        let updates = Observations { [userSession] in SessionState(userSession) }
        sessionTask = Task { [weak self] in
            for await state in updates {
                guard let self else {
                    return
                }
                guard state != handledSessionState else {
                    continue
                }
                let previousState = handledSessionState
                // Delivered notifications show the content of the account that logged out, and pending ones
                // include its session-expired reminder.
                if previousState.isLoggedIn && !state.isLoggedIn {
                    removeNotifications()
                }
                handledSessionState = state
                sessionChanged(from: previousState)
            }
        }

        if userSession.isLoggedIn && userSession.user == nil {
            checkAccount()
        } else {
            if userSession.isLoggedIn {
                // Updates the stored account; the screens show the stored one meanwhile.
                Task(priority: .high) { [accountService] in
                    _ = await accountService.getAccount()
                }
            }
            finishLaunch()
        }

        updateDeviceToken()
    }

    /// Loads the account, which the account service stores for the login it was loaded in.
    func checkAccount() {
        let step = beginLaunchStep(.checking)
        let sessionID = userSession.sessionID
        launchTask = Task(priority: .high) {
            _ = await accountService.getAccount()
            // A logout or a sign-out may have finished the launch while the account was loading.
            guard step == launchStep else {
                return
            }
            if userSession.sessionID == sessionID && userSession.isLoggedIn && userSession.user == nil {
                launchState = .failed
            } else {
                finishLaunch()
            }
        }
    }

    func beginLaunchStep(_ state: LaunchState) -> Int {
        launchStep += 1
        launchState = state
        return launchStep
    }

    func finishLaunch() {
        isLoggedIn = userSession.isLoggedIn
        didSetupNotifications = userSession.getCurrentNotificationDeviceConfiguration() != nil
        _ = beginLaunchStep(.finished)
        reportContentReadiness()
    }

    func sessionChanged(from previousState: SessionState) {
        if !isLoggedIn && userSession.isLoggedIn {
            updateDeviceToken()
            Task {
                await checkFeaturesAndUpdates(forceCheck: true)
            }
        }
        // A link of the ended session must not open in the next one. The previous session state tells whether it ended,
        // because isLoggedIn of the view model is still false while the launch is waiting for the account.
        if previousState.isLoggedIn && !userSession.isLoggedIn {
            deeplinkHandler.discardPendingLink()
        }
        if !userSession.isLoggedIn {
            // The login screen follows, whatever the launch screen was waiting for.
            _ = beginLaunchStep(.finished)
        }
        isLoggedIn = userSession.isLoggedIn
        didSetupNotifications = userSession.getCurrentNotificationDeviceConfiguration() != nil
        reportContentReadiness()
    }

    nonisolated static func removeAllNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        // No message notification remains to be counted.
        center.setBadgeCount(0)
    }

    func updateDeviceToken() {
        if let notificationConfig = userSession.getCurrentNotificationDeviceConfiguration(),
           !notificationConfig.skippedNotifications {

            userSession.notificationSetupError = nil

            Task {
                do {
                    let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.sound, .badge, .alert])

                    guard granted else { return }
                    // 2. Attempt registration for remote notifications on the main thread
                    UIApplication.shared.registerForRemoteNotifications()
                } catch {
                    log.error("Error registering for remote notification: \(error.localizedDescription)")
                }
            }
        }
    }
}

/// The values of the user session that `RootViewModel` reacts to.
private struct SessionState: Equatable, Sendable {
    let isLoggedIn: Bool
    let didSetupNotifications: Bool

    init(_ session: RootViewModelSession) {
        isLoggedIn = session.isLoggedIn
        didSetupNotifications = session.getCurrentNotificationDeviceConfiguration() != nil
    }
}

enum UpdateRequirement: Equatable {
    case upToDate
    case requiresUpdate(current: String, min: String)
    case recommendsUpdate
}

private struct AppVersion: Comparable {
    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        lhs.major < rhs.major ||
        lhs.major == rhs.major && lhs.minor < rhs.minor ||
        lhs.major == rhs.major && lhs.minor == rhs.minor && lhs.bugfix < rhs.bugfix
    }

    var major: Int = 0
    var minor: Int = 0
    var bugfix: Int = 0

    init(_ versionString: String) {
        let components = versionString.split(separator: ".")

        if components.count >= 1 {
            major = Int(components[0]) ?? 0
        }

        if components.count > 1 {
            minor = Int(components[1]) ?? 0
        }

        if components.count > 2 {
            bugfix = Int(components[2]) ?? 0
        }
    }
}
