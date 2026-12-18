//
//  DeeplinkHandler.swift
//  Artemis
//
//  Created by Sven Andabaka on 12.03.23.
//  Copyright © 2023 orgName. All rights reserved.
//

import Common
import Foundation
import SwiftyBeaver
import UserStore

protocol Deeplink {
    static func build(from url: URL) -> Self?
    /// Runs synchronously on the main actor, so that links are applied in the order they arrive.
    @MainActor
    func handle(with navigationController: NavigationController)
}

@MainActor
public class DeeplinkHandler {

    public static let shared = DeeplinkHandler()

    var navigationController: NavigationController?

    /// Whether the screens that links navigate to exist, that is the app is loaded, signed in and past the notification setup.
    private var isContentReady = false

    /// The newest link that arrived before the content was ready. It is applied once, when the content becomes ready.
    private(set) var pendingURL: URL?

    /// The base URL of the signed-in server, read on every link because the user can change the server.
    private let serverURL: () -> URL?

    init(
        serverURL: @escaping () -> URL? = { UserSessionFactory.shared.institution?.baseURL }
    ) {
        self.serverURL = serverURL
    }

    func setup(navigationController: NavigationController) {
        self.navigationController = navigationController
    }

    public func handle(path: String) {
        guard let url = URL(string: path, relativeTo: serverURL()) else {
            return
        }
        handle(url: url)
    }

    /// Handles the target path of a tapped push notification like a link opened outside the app.
    public func receive(path: String) {
        guard let url = URL(string: path, relativeTo: serverURL()) else {
            return
        }
        receive(url: url)
    }

    /// Handles a link that was opened outside the app, for example a universal link.
    /// In-app links of another server open in the browser, but this link already left the browser,
    /// so the user is told that it belongs to another server instead.
    /// A link that arrives before the content is ready, for example during the login, is kept until it is.
    public func receive(url: URL) {
        switch DeeplinkOrigin(url: url, serverURL: serverURL()) {
        case .current where isContentReady:
            handle(url: url)
        case .current:
            pendingURL = url
        case .otherServer:
            navigationController?.showOtherServerLink(url: url, serverURL: serverURL())
        case .invalid:
            log.info("Ignored a link that is not a web link of the signed-in server")
        }
    }

    /// Reports whether the screens that links navigate to exist, and applies the pending link once they do.
    public func setContentReady(_ isReady: Bool) {
        isContentReady = isReady
        guard isReady, let url = pendingURL else {
            return
        }
        pendingURL = nil
        // The server may have changed since the link arrived, and handle(url:) checks the origin again.
        if !handle(url: url) {
            log.info("Dropped a pending link that does not belong to the signed-in server")
        }
    }

    /// Forgets a pending link, for example because the user logged out before it was applied.
    public func discardPendingLink() {
        pendingURL = nil
    }

    /// - Returns: Whether a handler could handle the URL.
    @discardableResult
    public func handle(url: URL) -> Bool {
        guard DeeplinkOrigin(url: url, serverURL: serverURL()) == .current,
              let navigationController,
              let handler = buildHandler(from: url) else {
            return false
        }

        handler.handle(with: navigationController)

        return true
    }

    /// Whether `communication` is on screen, so that a notification about it needs no banner.
    @MainActor
    public func isShowing(_ communication: VisibleCommunication) -> Bool {
        navigationController?.isShowing(communication) ?? false
    }

    public func isReading(conversationId: Int64) -> Bool {
        navigationController?.isReading(conversationId: conversationId) ?? false
    }

    private func buildHandler(from url: URL) -> Deeplink? {
        // Attention: the order of the array matters; ordered from deepest to shallowest.
        let builders: [(URL) -> Deeplink?] = [
            ExerciseHandler.build,
            LectureHandler.build,
            MessageHandler.build,
            MessagesHandler.build,
            IrisHandler.build,
            CourseHandler.build,
            DashboardHandler.build,
            UnknownLinkHandler.build
        ]

        return builders
            .compactMap { builder in
                builder(url)
            }
            .first
    }
}
