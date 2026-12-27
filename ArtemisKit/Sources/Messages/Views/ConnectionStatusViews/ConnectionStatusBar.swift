//
//  ConnectionStatusBar.swift
//  ArtemisKit
//

import DesignLibrary
import SwiftUI

/// Shows a bar at the top of the content while the websocket has been connecting for a while, so that missing live
/// updates are explained, and while the messages could not be reloaded after a reconnect, with a retry.
struct ConnectionStatusBar: ViewModifier {
    @State private var viewModel = ConnectionStatusViewModel()

    /// The state of the screen's messages, or `nil` if the screen shows no messages.
    let dataStatus: ConversationDataStatus?
    let retry: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        content
            // Not a `safeAreaBar`: below a search field that hides while scrolling, its height feeds back into the scroll
            // position, and the list trembles under the finger.
            .safeAreaInset(edge: .top, spacing: 0) {
                switch viewModel.status(for: dataStatus) {
                case .hidden:
                    EmptyView()
                case .connecting:
                    progress(.connectionStatusConnecting)
                case .outdated:
                    Button {
                        retry?()
                    } label: {
                        Label(.connectionStatusOutdated, systemImage: "arrow.clockwise")
                            .font(.footnote)
                            .frame(maxWidth: .infinity, minHeight: .buttonMinSize)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .background(.bar)
                case .updating:
                    progress(.connectionStatusUpdating)
                }
            }
            .task {
                await viewModel.listen()
            }
    }

    private func progress(_ text: LocalizedStringResource) -> some View {
        HStack(spacing: .m) {
            ProgressView()
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // The same height as the retry button, so the content does not move when a retry starts.
        .frame(maxWidth: .infinity, minHeight: .buttonMinSize)
        .background(.bar)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: text))
    }
}

extension View {
    /// Adds the connection status bar. Pass the screen's `dataStatus` and `retry` to also show a failed reload after
    /// a reconnect.
    func connectionStatusBar(dataStatus: ConversationDataStatus? = nil, retry: (@MainActor () -> Void)? = nil) -> some View {
        modifier(ConnectionStatusBar(dataStatus: dataStatus, retry: retry))
    }
}
