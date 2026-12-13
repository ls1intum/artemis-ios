//
//  DeeplinkHandler.swift
//  Artemis
//
//  Created by Sven Andabaka on 12.03.23.
//  Copyright © 2023 orgName. All rights reserved.
//

import Common
import Foundation
import UserStore

protocol Deeplink {
    static func build(from url: URL) -> Self?
    func handle(with navigationController: NavigationController)
}

public class DeeplinkHandler {

    public static let shared = DeeplinkHandler()

    var navigationController: NavigationController?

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

    /// Handles a link that was opened outside the app, for example a universal link.
    /// In-app links of another server open in the browser, but this link already left the browser,
    /// so the user is told that it belongs to another server instead.
    @MainActor
    public func receive(url: URL) {
        switch DeeplinkOrigin(url: url, serverURL: serverURL()) {
        case .current:
            handle(url: url)
        case .otherServer:
            navigationController?.showOtherServerLink(url: url, serverURL: serverURL())
        case .invalid:
            log.info("Ignored a link that is not a web link of the signed-in server")
        }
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
