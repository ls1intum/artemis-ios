//
//  ForwardMessageView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 23.05.25.
//

import Common
import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

struct ForwardMessageView: View {
    let viewModel: MessageActionsViewModel

    @State private var sendViewModel: SendMessageViewModel

    @State private var showChannelPicker = false
    @State private var showTextfield = true

    init(viewModel: MessageActionsViewModel) {
        self.viewModel = viewModel

        let course = viewModel.conversationViewModel.course
        let conversation = viewModel.conversationViewModel.conversation
        let delegate = SendMessageViewModelDelegate(presentError: viewModel.conversationViewModel.presentError,
                                                    sendMessageWithResult: viewModel.forwardMessage)

        _sendViewModel = State(initialValue: SendMessageViewModel(course: course,
                                                                  conversation: conversation,
                                                                  configuration: .forwardMessage,
                                                                  delegate: delegate,
                                                                  presentKeyboardOnAppear: true))
    }

    var conversationName: String {
        viewModel.selectedConversation?.baseConversation.conversationName ?? "Select…"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading) {
                    Button {
                        withAnimation {
                            showChannelPicker = true
                        }
                    } label: {
                        HStack {
                            Text(R.string.localizable.conversation())
                            Spacer()
                            Text("\(conversationName) \(Image(systemName: "chevron.forward"))")
                                .foregroundStyle(.secondary)
                        }
                        .padding(.m * 1.5)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .cardModifier(backgroundColor: .gray.opacity(0.2))
                    .padding()

                    Spacer()

                    ForwardMessagePreviewView(viewModel: viewModel)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(R.string.localizable.forwardMessage())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        viewModel.showForwardSheet = false
                    }
                }
            }
            .navigationDestination(isPresented: $showChannelPicker) {
                PickConversationView(viewModel: viewModel)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if showTextfield {
                SendMessageView(viewModel: sendViewModel)
                    .disabled(!viewModel.canForward)
            }
        }
        .fontWeight(.regular)
        .onAppear {
            viewModel.preselectCurrentConversation()
        }
        .animation(.default, value: showTextfield)
        .onChange(of: showChannelPicker) { _, newValue in
            if newValue {
                showTextfield = false
            } else {
                Task {
                    // Show the text field only after the channel picker has finished closing.
                    try? await Task.sleep(for: .milliseconds(500))
                    showTextfield = true
                }
            }
        }
    }
}

private struct ForwardMessagePreviewView: View {
    let viewModel: MessageActionsViewModel
    var body: some View {
        if let message = viewModel.message.value {
            ForwardedMessageCell(message: message)
                .fixedSize(horizontal: false, vertical: true)
                .padding()
                .allowsHitTesting(false)
        }
    }
}

private struct PickConversationView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: MessageActionsViewModel
    @State private var searchText = ""

    var body: some View {
        DataStateView(data: $viewModel.allConversations) {
            await viewModel.loadConversations()
        } content: { conversations in
            if conversations.isEmpty {
                ContentUnavailableView(R.string.localizable.noForwardTargets(), systemImage: "bubble.left.and.bubble.right")
            } else {
                conversationList(conversations)
            }
        }
        .navigationTitle(R.string.localizable.conversation())
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if case .loading = viewModel.allConversations {
                await viewModel.loadConversations()
            }
        }
    }

    private func conversationList(_ conversations: [Conversation]) -> some View {
        List {
            let conversations = searchText.isEmpty ? conversations : conversations.filter {
                $0.baseConversation.conversationName.localizedStandardContains(searchText)
            }
            ForEach(conversations) { conversation in
                Button {
                    viewModel.selectedConversation = conversation
                    dismiss()
                } label: {
                    ConversationRowLabel(conversation: conversation.baseConversation)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
    }
}
