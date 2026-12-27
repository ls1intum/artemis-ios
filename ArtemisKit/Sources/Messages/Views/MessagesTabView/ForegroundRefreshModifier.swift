//
//  ForegroundRefreshModifier.swift
//  ArtemisKit
//

import SwiftUI

/// Runs `refresh` whenever the app returns to the foreground, because updates can be missed in the background, where
/// the websocket does not run. It does not run on the first appearance, which loads the content anyway.
struct ForegroundRefreshModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    let refresh: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    Task {
                        await refresh()
                    }
                }
            }
    }
}
