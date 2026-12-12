//
//  RootViewModel.swift
//  Artemis
//
//  Created by Sven Andabaka on 12.01.23.
//  Copyright © 2023 orgName. All rights reserved.
//

import Common
import Foundation
import Observation
import PushNotifications
import ProfileInfo
import SwiftUI
import SharedServices
import UserStore

@MainActor
@Observable
class RootViewModel {

    var isLoading = true
    var isLoggedIn = false
    var didSetupNotifications = false
    var updateRequirement: UpdateRequirement = .upToDate

    @ObservationIgnored private let userSession: RootViewModelSession
    @ObservationIgnored private let accountService: AccountService
    private let removeNotifications: @MainActor () -> Void

    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    /// The values of the session that were last handled, so that a change of another value of the session is ignored.
    @ObservationIgnored private var handledSessionState: SessionState

    init(
        userSession: RootViewModelSession = UserSessionFactory.shared,
        accountService: AccountService = AccountServiceFactory.shared,
        removeNotifications: @escaping @MainActor () -> Void = RootViewModel.removeAllNotifications
    ) {
        self.userSession = userSession
        self.accountService = accountService
        self.removeNotifications = removeNotifications
        self.handledSessionState = SessionState(userSession)

        start()
    }

    deinit {
        sessionTask?.cancel()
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
}

private extension RootViewModel {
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
                // Delivered notifications show the content of the account that logged out, and pending ones
                // include its session-expired reminder.
                if handledSessionState.isLoggedIn && !state.isLoggedIn {
                    removeNotifications()
                }
                handledSessionState = state
                sessionChanged()
            }
        }

        Task(priority: .high) {
            let user = await accountService.getAccount()

            switch user {
            case .loading, .failure:
                userSession.setTokenExpired(expired: false)
            case .done:
                isLoggedIn = userSession.isLoggedIn
                if isLoggedIn, let user = user.value {
                    userSession.user = user
                }
                didSetupNotifications = userSession.getCurrentNotificationDeviceConfiguration() != nil
            }
            isLoading = false
        }

        updateDeviceToken()
    }

    func sessionChanged() {
        if !isLoggedIn && userSession.isLoggedIn {
            updateDeviceToken()
            Task {
                await checkFeaturesAndUpdates(forceCheck: true)
            }
        }
        isLoggedIn = userSession.isLoggedIn
        didSetupNotifications = userSession.getCurrentNotificationDeviceConfiguration() != nil
    }

    nonisolated static func removeAllNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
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
