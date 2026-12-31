//
//  CreateOrAddToChatView.swift
//  
//
//  Created by Sven Andabaka on 23.04.23.
//

import Common
import SwiftUI
import SharedModels
import DesignLibrary
import Navigation
import Extensions

struct CreateOrAddToChatView: View {

    enum Configuration {
        case createChat
        case addToChat(Conversation)
    }

    @FocusState private var focused
    @Environment(\.dismiss) var dismiss
    @Environment(NavigationController.self) var navigationController

    @LazyViewModel var viewModel: CreateChatViewModel

    var configuration: Configuration

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                selectedUsers
                TextField(String(localized: .searchUsersLabel), text: $viewModel.searchText)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .padding(.horizontal, .l)
                roleFilter
                searchResults
            }
            .loadingIndicator(isLoading: $viewModel.isLoading)
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(saveButtonLabel) {
                        viewModel.isLoading = true
                        Task(priority: .userInitiated) {
                            switch configuration {
                            case .createChat:
                                let newChatId = await viewModel.createChat()
                                viewModel.isLoading = false
                                if let newChatId {
                                    dismiss()
                                    navigationController.goToCourseConversation(courseId: viewModel.courseId, conversationId: newChatId)
                                }
                            case .addToChat(let conversation):
                                let success = await viewModel.addUsersToConversation(conversation)
                                viewModel.isLoading = false
                                if success {
                                    dismiss()
                                }
                            }
                        }
                    }.disabled(viewModel.selectedUsers.isEmpty)
                }
            }
            .onAppear {
                focused = true
            }
            .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
        }
    }
}

extension CreateOrAddToChatView {
    init(courseId: Int, configuration: Configuration) {
        self.init(viewModel: CreateChatViewModel(courseId: courseId), configuration: configuration)
    }
}

private extension CreateOrAddToChatView {
    var navigationTitle: String {
        switch configuration {
        case .createChat:
            return String(localized: .newConversationTitle)
        case .addToChat:
            return ""
        }
    }

    var saveButtonLabel: String {
        String(localized: .addSelectedUsers(viewModel.selectedUsers.count))
    }

    var selectedUsers: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(viewModel.selectedUsers.reversed(), id: \.id) { user in
                    if let name = user.name {
                        Button {
                            viewModel.unstage(user: user)
                        } label: {
                            HStack {
                                ProfilePictureView(user: user, role: nil, course: .mock, size: 25)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                                Text(name)
                            }
                            .padding(.m)
                            .background(Color.Artemis.artemisBlue, in: .rect(cornerRadius: .m))
                        }.buttonStyle(.plain)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.l, for: .scrollContent)
        .listRowInsets(.none)
        .frame(height: viewModel.selectedUsers.isEmpty ? 0 : nil)
    }

    var roleFilter: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(UserSearchRole.allCases, id: \.self) { role in
                    Toggle(role.displayName, isOn: Binding {
                        viewModel.searchedRoles.contains(role)
                    } set: { isIncluded in
                        viewModel.setSearch(for: role, isIncluded: isIncluded)
                    })
                    .toggleStyle(.button)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, .l, for: .scrollContent)
        .fixedSize(horizontal: false, vertical: true)
    }

    var searchResults: some View {
        DataStateView(data: $viewModel.searchResults) {
            await viewModel.loadUsers()
        } content: { users in
            if viewModel.searchText.count < 3 {
                ContentUnavailableView(String(localized: .enterAtLeast3Characters),
                                       systemImage: "magnifyingglass")
            } else {
                List {
                    let displayedUsers = users.filter({ user in !viewModel.selectedUsers.contains(where: { $0.id == user.id }) })
                    ForEach(displayedUsers, id: \.id) { user in
                        if let name = user.name {
                            Button {
                                viewModel.stage(user: user)
                            } label: {
                                HStack {
                                    ProfilePictureView(user: user, role: nil, course: .mock, size: 25)
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                    Text(name)
                                }
                            }
                        }
                    }
                    if displayedUsers.isEmpty {
                        ContentUnavailableView(String(localized: .noMatchingUsers),
                                               systemImage: "person.slash.fill")
                    }
                }
                .listStyle(.plain)
            }
        }
    }
}

private extension UserSearchRole {
    var displayName: String {
        switch self {
        case .students: String(localized: .searchStudents)
        case .tutors: String(localized: .searchTutors)
        case .instructors: String(localized: .searchInstructors)
        }
    }
}

#Preview {
    CreateOrAddToChatView(
        viewModel: {
            let viewModel = CreateChatViewModel(courseId: 0)
            viewModel.selectedUsers = [
                MessagesServiceStub.alice,
                MessagesServiceStub.bob
            ]
            viewModel.searchResults = .done(response: [
                MessagesServiceStub.charlie
            ])
            return viewModel
        }(),
        configuration: .createChat)
}
