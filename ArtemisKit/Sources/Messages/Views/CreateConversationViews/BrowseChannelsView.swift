//
//  BrowseChannelsView.swift
//  
//
//  Created by Sven Andabaka on 21.04.23.
//

import Common
import SwiftUI
import SharedModels
import DesignLibrary
import Navigation
import Extensions

struct BrowseChannelsView: View {

    @LazyViewModel private var viewModel: BrowseChannelsViewModel

    @State private var searchText = ""

    var filteredResults: [Channel] {
        (viewModel.allChannels.value ?? []).filter {
            $0.conversationName.lowercased().contains(searchText.lowercased()) || ($0.description?.lowercased().contains(searchText.lowercased()) ?? false)
        }
    }

    @Environment(\.dismiss) var dismiss

    init(courseId: Int) {
        _viewModel = LazyViewModel(wrappedValue: BrowseChannelsViewModel(courseId: courseId))
    }

    var body: some View {
        NavigationView {
            List {
                DataStateView(data: $viewModel.allChannels,
                              retryHandler: { await viewModel.getAllChannels() }) { allChannels in
                    if searchText.isEmpty {
                        ForEach(allChannels, id: \.id) { channel in
                            ChannelRow(viewModel: viewModel, channel: channel, dismissAction: dismiss)
                        }
                    } else {
                        ForEach(filteredResults, id: \.id) { channel in
                            ChannelRow(viewModel: viewModel, channel: channel, dismissAction: dismiss)
                        }
                    }
                }
            }
            .searchable(text: $searchText)
            .task {
                await viewModel.getAllChannels()
            }
            .navigationTitle(.browseChannelsNavTitel)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct ChannelRow: View {

    @Environment(NavigationController.self) var navigationController

    @Bindable var viewModel: BrowseChannelsViewModel

    let channel: Channel
    let dismissAction: DismissAction

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                HStack {
                    if let icon = channel.icon {
                        icon
                            .scaledToFit()
                            .frame(width: .extraSmallImage, height: .extraSmallImage)
                    }
                    Text(channel.conversationName)
                }.bold()
                HStack {
                    if channel.isMember ?? false {
                        Chip(text: String(localized: .joinedLabel), backgroundColor: .Artemis.badgeSuccessColor)
                    }
                    Text(String(localized: .numberOfMembers(channel.numberOfMembers ?? 0)))
                }
                if let description = channel.description {
                    Text(description)
                        .font(.caption)
                }
            }
            Spacer()
            if !(channel.isMember ?? false) {
                Button(.joinButtonLabel) {
                    viewModel.isLoading = true
                    Task(priority: .userInitiated) {
                        let success = await viewModel.joinChannel(channelId: channel.id)
                        viewModel.isLoading = false
                        if success {
                            dismissAction()
                        }
                    }
                }
                    .buttonStyle(ArtemisButton())
                    .loadingIndicator(isLoading: $viewModel.isLoading)
            }
        }
            .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
    }
}
