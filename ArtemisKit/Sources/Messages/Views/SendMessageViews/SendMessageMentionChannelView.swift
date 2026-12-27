//
//  SendMessageMentionChannelView.swift
//
//
//  Created by Nityananda Zbil on 02.12.23.
//

import DesignLibrary
import SwiftUI

struct SendMessageMentionChannelView: View {
    @State var viewModel: SendMessageMentionChannelViewModel

    @Bindable var sendMessageViewModel: SendMessageViewModel

    var body: some View {
        DataStateView(data: $viewModel.channels) {
            if let candidate = sendMessageViewModel.searchChannel().map(String.init) {
                await viewModel.search(idOrName: candidate)
            }
        } content: { channels in
            if channels.isEmpty {
                if let candidate = sendMessageViewModel.searchChannel().map(String.init) {
                    ContentUnavailableView.search(text: candidate)
                } else {
                    ContentUnavailableView(String(localized: .channelsUnavailable), systemImage: "magnifyingglass")
                }
            } else {
                ScrollView {
                    // Inside of a bar, a scroll view does not stack its content by itself.
                    LazyVStack {
                        ForEach(channels) { channel in
                            HStack {
                                Button {
                                    sendMessageViewModel.replace(channel: channel)
                                } label: {
                                    Label(channel.name, systemImage: "number")
                                }
                                .foregroundStyle(.secondary)
                                Spacer()
                            }
                            Divider()
                        }
                    }
                }
                .contentMargins([.horizontal, .top], .l, for: .scrollContent)
            }
        }
        .task(id: sendMessageViewModel.editor.completion) {
            if let candidate = sendMessageViewModel.searchChannel().map(String.init) {
                await viewModel.search(idOrName: candidate)
            }
        }
    }
}
