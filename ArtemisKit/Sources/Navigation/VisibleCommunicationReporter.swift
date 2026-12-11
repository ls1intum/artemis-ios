//
//  VisibleCommunicationReporter.swift
//  ArtemisKit
//

import SwiftUI

/// Reports a conversation or thread as visible while its view is on screen and the scene is active.
struct VisibleCommunicationReporter: ViewModifier {
    private struct Visibility: Equatable {
        let communication: VisibleCommunication?
        let isActive: Bool
    }

    @Environment(NavigationController.self) private var navigationController
    @Environment(\.scenePhase) private var scenePhase

    let communication: VisibleCommunication?

    func body(content: Content) -> some View {
        content
            // `.task` instead of `onAppear` and `onDisappear`, whose spurious calls during split view and tab
            // transitions could leave a conversation counted as visible.
            .task(id: Visibility(communication: communication, isActive: scenePhase == .active)) {
                guard scenePhase == .active, let communication else {
                    return
                }
                await navigationController.show(communication)
            }
    }
}

public extension View {
    /// Marks `communication` as on screen, so that notifications about it are not shown as banners.
    func reportsVisibleCommunication(_ communication: VisibleCommunication?) -> some View {
        modifier(VisibleCommunicationReporter(communication: communication))
    }
}
