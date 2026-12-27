//
//  ConversationInfoSheetView.swift
//
//
//  Created by Sven Andabaka on 23.04.23.
//

import SwiftUI
import Common
import SharedModels
import DesignLibrary
import UserStore
import Navigation
import Extensions

private enum MembersSection {
    static let id = "members"
}

struct ConversationInfoSheetView: View {
    @Environment(NavigationController.self) var navigationController
    @Environment(\.dismiss) var dismiss

    @LazyViewModel private var viewModel: ConversationInfoSheetViewModel

    // Triggers view update
    @Binding private var conversation: Conversation
    /// Changes whenever the server announces a change of the conversation, which the members may have to show.
    private let membershipRevision: Int
    @State private var showDeleteConfirmation = false
    @State private var showLeaveConfirmation = false
    @State private var showTogglePrivacyAlert = false
    @State private var togglePrivacyTargetIsPublic = true
    @State private var moderatorRoleChange: ModeratorRoleConfirmation.Change?

    var body: some View {
        NavigationView {
            ScrollViewReader { proxy in
                List {
                    InfoSection(viewModel: viewModel, conversation: $conversation)
                    membersSection
                    switch conversation {
                    case .channel, .groupChat:
                        actionsSection
                    default:
                        EmptyView()
                    }
                }
                // The members are far below the fold and the keyboard covers what is left, so a search takes the user to them.
                .onChange(of: viewModel.searchText) { _, searchText in
                    if !searchText.isEmpty {
                        withAnimation {
                            proxy.scrollTo(MembersSection.id, anchor: .top)
                        }
                    }
                }
            }
            .searchable(text: $viewModel.searchText, prompt: String(localized: .searchMembersPrompt))
            .task(id: viewModel.searchText) {
                // The next keystroke cancels this task and starts a new one, so only the text the user stopped at is searched.
                // The cancellation ends the sleep with an error that needs no handling, the guard below returns.
                if !viewModel.searchText.isEmpty {
                    try? await Task.sleep(for: .milliseconds(300))
                }
                guard !Task.isCancelled else {
                    return
                }
                await viewModel.searchMembers()
            }
            .onChange(of: membershipRevision) {
                Task {
                    await viewModel.reloadMembers()
                }
            }
            .navigationTitle(conversation.baseConversation.conversationName)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
            .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
            .loadingIndicator(isLoading: $viewModel.isLoading)
            // The close button is disabled while a request runs. Swiping the sheet away would let the user open
            // other screens, which leaving the conversation then could not tell apart from its own.
            .interactiveDismissDisabled(viewModel.isLoading)
            .moderatorRoleConfirmation(change: $moderatorRoleChange) { change in
                Task {
                    await viewModel.setModeratorRole(change.isModerator, for: change.member)
                }
            }
            .sheet(isPresented: $viewModel.isAddMemberSheetPresented) {
                viewModel.isLoading = true
                Task {
                    await viewModel.refreshConversation()
                    await viewModel.loadMembers()
                    viewModel.isLoading = false
                }
            } content: {
                CreateOrAddToChatView(courseId: viewModel.course.id, configuration: .addToChat(conversation))
            }
            .alert(isPresented: $showTogglePrivacyAlert) {
                return Alert(
                    title: Text(togglePrivacyTargetIsPublic ? String(localized: .confirmPublicChannelTitle) : String(localized: .confirmPrivateChannelTitle)),
                    message: Text(togglePrivacyTargetIsPublic ? String(localized: .confirmPublicChannelMessage) : String(localized: .confirmPrivateChannelMessage)),
                    primaryButton:
                        .default(Text(togglePrivacyTargetIsPublic ? String(localized: .toggleToPublicButton) : String(localized: .toggleToPrivateButton))) {
                            viewModel.isLoading = true
                            Task {
                                await viewModel.toggleChannelPrivacy()
                                viewModel.isLoading = false
                            }
                        },
                    secondaryButton: .cancel()
                )
            }
        }
    }
}

extension ConversationInfoSheetView {
    init(course: CourseForOverviewDTO, conversation: Binding<Conversation>, membershipRevision: Int) {
        self.init(viewModel: ConversationInfoSheetViewModel(course: course, conversation: conversation),
                  conversation: conversation,
                  membershipRevision: membershipRevision)
    }
}

private extension ConversationInfoSheetView {
    var actionsSection: some View {
        Section(.settings) {
            if viewModel.canAddUsers {
                Button(.addUsers, systemImage: "person.fill.badge.plus") {
                    viewModel.isAddMemberSheetPresented = true
                }
            }

            let isFavorite = conversation.baseConversation.isFavorite ?? false
            Button(isFavorite ? String(localized: .removeFavorite) : String(localized: .addFavorite), systemImage: "heart") {
                Task {
                    await viewModel.setIsConversationFavorite(isFavorite: !isFavorite)
                }
            }
            .symbolVariant(isFavorite ? .slash.fill : .fill)
            .foregroundStyle(.orange)

            if let channel = conversation.baseConversation as? Channel,
               channel.hasChannelModerationRights ?? false {
                let isPublic = channel.isPublic == true
                Button(isPublic ? String(localized: .toggleToPrivateChannel) : String(localized: .toggleToPublicChannel),
                       systemImage: isPublic ? "lock.fill" : "number") {
                    togglePrivacyTargetIsPublic = !isPublic
                    showTogglePrivacyAlert = true
                }
                .foregroundColor(.Artemis.artemisBlue)

                if channel.isArchived ?? false {
                    Button(.unarchiveChannelButtonLabel, systemImage: "archivebox.fill") {
                        viewModel.isLoading = true
                        Task {
                            await viewModel.unarchiveChannel()
                            viewModel.isLoading = false
                        }
                    }
                    .foregroundColor(.Artemis.artemisBlue)
                } else {
                    Button(.archiveChannelButtonLabel, systemImage: "archivebox.fill") {
                        viewModel.isLoading = true
                        Task {
                            await viewModel.archiveChannel()
                            viewModel.isLoading = false
                        }
                    }
                    .foregroundColor(.Artemis.artemisBlue)
                }
                if viewModel.canDeleteChannel {
                    Button(.deleteChannel, systemImage: "trash.fill", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                    .foregroundColor(.Artemis.badgeDangerColor)
                    .confirmationDialog(String(localized: .deleteChannel), isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                        Button(.delete, role: .destructive) {
                            viewModel.isLoading = true
                            Task {
                                let success = await viewModel.deleteChannel()
                                if success {
                                    navigationController.selectedPath = nil
                                } else {
                                    viewModel.isLoading = false
                                }
                            }
                        }

                        Button(.cancel) {}
                    } message: {
                        Text(String(localized: .confirmDeleteMessage(conversation.baseConversation.conversationName)))
                    }
                }
            }
            if viewModel.canLeaveConversation {
                Button(.leaveConversationButtonLabel, systemImage: "rectangle.portrait.and.arrow.forward") {
                    showLeaveConfirmation = true
                }
                .foregroundColor(.Artemis.badgeDangerColor)
                .confirmationDialog(.leaveConversationButtonLabel, isPresented: $showLeaveConfirmation, titleVisibility: .visible) {
                    Button(.leave, role: .destructive) {
                        Task {
                            await viewModel.leave(closing: navigationController)
                        }
                    }
                    Button(.cancel, role: .cancel) {}
                } message: {
                    Text(String(localized: .confirmLeaveMessage(conversation.baseConversation.conversationName)))
                }
            }
        }
    }

    private var membersSection: some View {
        Section {
            DataStateView(data: $viewModel.members) {
                await viewModel.loadMembers()
            } content: { members in
                if members.isEmpty {
                    Text(.noMembersFound)
                        .foregroundStyle(.secondary)
                }
                ForEach(members, id: \.id) { member in
                    if let name = member.name {
                        HStack {
                            ProfilePictureView(
                                user: member,
                                role: nil,
                                course: viewModel.course,
                                size: 25,
                                actions: [
                                    moderatorRoleAction(member: member),
                                    ProfileInfoSheetAction(
                                        title: String(localized: .removeUserButtonLabel),
                                        iconName: "person.badge.minus",
                                        isDestructive: true,
                                        isEnabled: UserSessionFactory.shared.user?.login != member.login && viewModel.canRemoveUsers,
                                        action: {
                                            removeFromConversation(user: member)
                                        })
                                ])
                            Text(name)
                            Spacer()
                            if member.isChannelModerator == true {
                                Chip(text: String(localized: .moderatorLabel), backgroundColor: .Artemis.badgeSuccessColor)
                            }
                            if UserSessionFactory.shared.user?.login == member.login {
                                Chip(text: String(localized: .youLabel), backgroundColor: .Artemis.artemisBlue)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            removeUserButton(member: member)
                            moderatorRoleButton(member: member)
                        }
                    }
                }
            }
        } header: {
            Text(String(localized: .membersLabel(conversation.baseConversation.numberOfMembers ?? 0)))
                .id(MembersSection.id)
        } footer: {
            pageActions
        }
    }

    @ViewBuilder
    func removeUserButton(member: ConversationUser) -> some View {
        if UserSessionFactory.shared.user?.login != member.login,
           viewModel.canRemoveUsers {
            Button(.removeUserButtonLabel, systemImage: "person.badge.minus", role: .destructive) {
                removeFromConversation(user: member)
            }
            .foregroundStyle(.red)
        }
    }

    /// Makes the member a moderator or takes the role away, after a confirmation.
    @ViewBuilder
    func moderatorRoleButton(member: ConversationUser) -> some View {
        if viewModel.canGrantModeratorRole(to: member) {
            Button(.makeModeratorButtonLabel, systemImage: "shield.lefthalf.filled") {
                moderatorRoleChange = .init(member: member, isModerator: true)
            }
            .tint(.Artemis.artemisBlue)
        } else if viewModel.canRevokeModeratorRole(from: member) {
            Button(.revokeModeratorButtonLabel, systemImage: "shield.slash") {
                moderatorRoleChange = .init(member: member, isModerator: false)
            }
            .tint(.orange)
        }
    }

    private func moderatorRoleAction(member: ConversationUser) -> ProfileInfoSheetAction {
        let isGrant = viewModel.canGrantModeratorRole(to: member)
        return ProfileInfoSheetAction(
            title: isGrant ? String(localized: .makeModeratorButtonLabel) : String(localized: .revokeModeratorButtonLabel),
            iconName: isGrant ? "shield.lefthalf.filled" : "shield.slash",
            isDestructive: false,
            isEnabled: isGrant || viewModel.canRevokeModeratorRole(from: member),
            action: {
                moderatorRoleChange = .init(member: member, isModerator: isGrant)
            })
    }

    private func removeFromConversation(user: ConversationUser) {
        viewModel.isLoading = true
        Task {
            await viewModel.removeMemberFromConversation(member: user)
            viewModel.isLoading = false
        }
    }

    @ViewBuilder var pageActions: some View {
        if viewModel.showsMemberPageControls {
            HStack(spacing: .l) {
                Spacer()
                Text("\(Image(systemName: "chevron.backward")) \(String(localized: .previous))")
                    .onTapGesture {
                        Task {
                            await viewModel.loadPreviousMemberPage()
                        }
                    }
                    .disabled(viewModel.page == 0)
                    .foregroundColor(viewModel.page == 0 ? .Artemis.buttonDisabledColor : .Artemis.artemisBlue)
                Text("\(viewModel.page + 1)")
                Text("\(String(localized: .next)) \(Image(systemName: "chevron.forward"))")
                    .onTapGesture {
                        Task {
                            await viewModel.loadNextMemberPage()
                        }
                    }
                    .disabled(!viewModel.hasNextMemberPage)
                    .foregroundColor(viewModel.hasNextMemberPage ? .Artemis.artemisBlue : .Artemis.buttonDisabledColor)
                Spacer()
            }.font(.body)
        }
    }
}

// MARK: - InfoSection

private struct InfoSection: View {
    @Bindable var viewModel: ConversationInfoSheetViewModel

    // Triggers view update
    @Binding var conversation: Conversation

    @State private var showChangeNameAlert = false
    @State private var newName = ""

    @State private var showChangeTopicAlert = false
    @State private var newTopic = ""

    @State private var showChangeDescriptionAlert = false
    @State private var newDescription = ""

    var body: some View {
        Group {
            channelSections
            if let groupChat = conversation.baseConversation as? GroupChat {
                Section(.nameLabel) {
                    HStack {
                        Text(groupChat.name ?? String(localized: .noNameSet))
                        if groupChat.isMember ?? false {
                            Spacer()
                            Button(action: { showChangeNameAlert = true }, label: {
                                Image(systemName: "pencil")
                            })
                        }
                    }
                }
            }
            if conversation.baseConversation.creator?.name != nil || conversation.baseConversation.creationDate != nil {
                Section(.moreInfoLabel) {
                    if let creator = conversation.baseConversation.creator?.name {
                        Text(.createdByLabel)
                            .badge(creator)
                    }
                    if let creationDate = conversation.baseConversation.creationDate {
                        Text(.createdOnLabel)
                            .badge(creationDate.mediumDateShortTime)
                    }
                }
            }
        }
        .onAppear {
            newName = conversation.baseConversation.conversationName
        }
        .alert(String(localized: .editNameTitle), isPresented: $showChangeNameAlert) {
            TextField(String(localized: .newNameLabel), text: $newName)
            Button(.ok) {
                viewModel.isLoading = true
                Task {
                    await viewModel.editName(newName: newName)
                }
            }
            Button(.cancel, role: .cancel) { }
        }
        .textCase(nil)
    }
}

private extension InfoSection {
    @ViewBuilder var channelSections: some View {
        if let channel = conversation.baseConversation as? Channel {
            Section(.nameLabel) {
                HStack {
                    Text(channel.name ?? String(localized: .noNameSet))
                    if channel.hasChannelModerationRights ?? false {
                        Spacer()
                        Button {
                            showChangeNameAlert = true
                        } label: {
                            Image(systemName: "pencil")
                        }
                    }
                }
            }
            Section(.topicLabel) {
                HStack {
                    Text(channel.topic ?? String(localized: .noTopicSet))
                    if channel.hasChannelModerationRights ?? false {
                        Spacer()
                        Button {
                            showChangeTopicAlert = true
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .alert(String(localized: .editTopicTitle), isPresented: $showChangeTopicAlert) {
                            TextField(String(localized: .newTopicLabel), text: $newTopic)
                            Button(.ok) {
                                viewModel.isLoading = true
                                Task {
                                    await viewModel.editTopic(newTopic: newTopic)
                                }
                            }
                            Button(.cancel, role: .cancel) { }
                        }
                        .textCase(nil)
                    }
                }
            }
            Section(.description) {
                HStack {
                    Text(channel.description ?? String(localized: .noDescriptionSet))
                    if channel.hasChannelModerationRights ?? false {
                        Spacer()
                        Button {
                            showChangeDescriptionAlert = true
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .alert(String(localized: .editDescriptionLabel), isPresented: $showChangeDescriptionAlert) {
                            TextField(String(localized: .newDescriptionLabel), text: $newDescription)
                            Button(.ok) {
                                viewModel.isLoading = true
                                Task {
                                    await viewModel.editDescription(newDescription: newDescription)
                                }
                            }
                            Button(.cancel, role: .cancel) {}
                        }
                        .textCase(nil)
                    }
                }
            }
            .onAppear {
                newTopic = channel.topic ?? ""
                newDescription = channel.description ?? ""
            }
        }
    }
}
// swiftlint:disable:this file_length
