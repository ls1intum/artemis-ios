//
//  CreateChannelView.swift
//  
//
//  Created by Sven Andabaka on 23.04.23.
//

import SwiftUI
import DesignLibrary
import SharedModels
import Common
import Navigation

struct CreateChannelView: View {

    @Environment(\.dismiss) var dismiss
    @Environment(NavigationController.self) var navigationController

    @State private var viewModel = CreateChannelViewModel()

    let courseId: Int

    var body: some View {
        NavigationStack {
            Form {
                Section(.channelNameLabel) {
                    VStack {
                        HStack {
                            Text("#")
                            TextField(String(localized: .channelNameLabel), text: $viewModel.name)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                        }

                        if let warningText = viewModel.nameFormatText {
                            Text(warningText)
                                .foregroundColor(.Artemis.badgeDangerColor)
                                .font(.caption)
                        }
                    }
                }

                Section(.descriptionOptional) {
                    TextField(String(localized: .description), text: $viewModel.description)
                }

                Section {
                    VStack(alignment: .leading) {
                        Picker(String(localized: .channelType), selection: $viewModel.channelType) {
                            ForEach(ChannelType.allCases, id: \.self) { type in
                                Text(type.title)
                            }
                        }
                        Text(viewModel.channelType.description)
                            .font(.caption2)
                            .foregroundColor(.Artemis.secondaryLabel)
                    }

                    VStack(alignment: .leading) {
                        Toggle(String(localized: .announcementChannelLabel), isOn: $viewModel.isAnnouncement)
                        Text(.announcementChannelDescription)
                            .font(.caption2)
                            .foregroundColor(.Artemis.secondaryLabel)
                    }
                }

                Button(.createChannelButtonLabel) {
                    Task(priority: .userInitiated) {
                        let newChannelId = await viewModel.createChannel(for: courseId)

                        if let newChannelId {
                            dismiss()
                            navigationController.goToCourseConversation(courseId: courseId, conversationId: newChannelId)
                        }
                    }
                }
                .buttonStyle(ArtemisButton())
                .frame(maxWidth: .infinity, alignment: .trailing)
                .listRowBackground(Color.clear)
            }
            .listRowSpacing(0)
            .navigationTitle(.createChannelNavTitel)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
            }
            .alert(isPresented: viewModel.showError, error: viewModel.error, actions: {})
        }
    }
}
