//
//  ConnectionStatusBar.swift
//  ArtemisKit
//

import DesignLibrary
import SwiftUI

/// Shows a bar at the top of the content while the websocket has been connecting for a while, so that missing live
/// updates are explained.
struct ConnectionStatusBar: ViewModifier {
    @State private var viewModel = ConnectionStatusViewModel()

    func body(content: Content) -> some View {
        content
            .safeAreaBar(edge: .top) {
                if viewModel.isConnecting {
                    HStack(spacing: .m) {
                        ProgressView()
                        Text(.connectionStatusConnecting)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, .s)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(localized: .connectionStatusConnecting))
                }
            }
            .task {
                await viewModel.listen()
            }
    }
}

extension View {
    func connectionStatusBar() -> some View {
        modifier(ConnectionStatusBar())
    }
}
