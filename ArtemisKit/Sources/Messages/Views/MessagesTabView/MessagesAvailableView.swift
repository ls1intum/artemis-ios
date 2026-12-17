//
//  MessagesTabView.swift
//
//
//  Created by Sven Andabaka on 03.04.23.
//

import Common
import DesignLibrary
import Faq
import Navigation
import Notifications
import SharedModels
import SwiftUI
import Extensions

public struct MessagesAvailableView: View {

    @Environment(NavigationController.self) var navController
    @Environment(\.scenePhase) private var scenePhase
    @LazyViewModel private var viewModel: MessagesAvailableViewModel

    @State var columnVisibilty: NavigationSplitViewVisibility = .doubleColumn

    private var selectedConversation: Binding<ConversationPath?> {
        navController.selectedPathBinding()
    }

    public init(course: CourseForOverviewDTO) {
        self._viewModel = LazyViewModel(wrappedValue: MessagesAvailableViewModel(course: course))
    }

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibilty) {
            DataStateView(data: $viewModel.allConversations) {
                await viewModel.loadConversations()
            } content: { conversations in
                ConversationListView(viewModel: viewModel,
                                     conversations: conversations,
                                     selectedConversation: selectedConversation)
            }
            .scrollContentBackground(.hidden)
            .listSectionSpacing(.compact)
            .refreshable {
                await viewModel.loadConversations()
            }
            .task {
                await viewModel.loadConversations()
            }
            .onAppear {
                viewModel.subscribeToWebsocketUpdates()
            }
            // Updates can be missed in the background, where the websocket does not run.
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    Task {
                        await viewModel.refreshConversationsSilently()
                    }
                }
            }
            .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
            .loadingIndicator(isLoading: $viewModel.isLoading)
            .sheet(isPresented: $viewModel.isCodeOfConductPresented) {
                NavigationStack {
                    ScrollView {
                        CodeOfConductView(course: viewModel.course)
                    }
                    .contentMargins(.l, for: .scrollContent)
                    .navigationTitle(.codeOfConduct)
                    .navigationBarTitleDisplayMode(.inline)
                    .handlesContentLinks()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                viewModel.isCodeOfConductPresented = false
                            } label: {
                                Text(.done)
                            }
                        }
                    }
                }
            }
            .courseToolbar()
        } detail: {
            NavigationStack(path: Bindable(navController).tabPath) {
                Group {
                    if let path = navController.selectedPath as? ConversationPath {
                        ConversationPathView(path: path)
                            .id(path.id)
                    } else {
                        SelectDetailView()
                    }
                }
                .modifier(NavigationDestinationMessagesModifier())
                .navigationDestination(for: FaqPath.self) { path in
                    FaqPathView(path: path)
                }
            }
        }
    }
}
