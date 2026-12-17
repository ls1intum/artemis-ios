//
//  ConversationInfoSheetView.swift
//
//
//  Created by Sven Andabaka on 23.04.23.
//

import RswiftResources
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
            .searchable(text: $viewModel.searchText, prompt: R.string.localizable.searchMembersPrompt())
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
                let loc = R.string.localizable
                return Alert(
                    title: Text(togglePrivacyTargetIsPublic ? loc.confirmPublicChannelTitle() : loc.confirmPrivateChannelTitle()),
                    message: Text(togglePrivacyTargetIsPublic ? loc.confirmPublicChannelMessage() : loc.confirmPrivateChannelMessage()),
                    primaryButton:
                        .default(Text(togglePrivacyTargetIsPublic ? loc.toggleToPublicButton() : loc.toggleToPrivateButton())) {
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
        Section(R.string.localizable.settings()) {
            if viewModel.canAddUsers {
                Button(R.string.localizable.addUsers(), systemImage: "person.fill.badge.plus") {
                    viewModel.isAddMemberSheetPresented = true
                }
            }

            let isFavorite = conversation.baseConversation.isFavorite ?? false
            Button(isFavorite ? R.string.localizable.removeFavorite() : R.string.localizable.addFavorite(), systemImage: "heart") {
                Task {
                    await viewModel.setIsConversationFavorite(isFavorite: !isFavorite)
                }
            }
            .symbolVariant(isFavorite ? .slash.fill : .fill)
            .foregroundStyle(.orange)

            if let channel = conversation.baseConversation as? Channel,
               channel.hasChannelModerationRights ?? false {
                let isPublic = channel.isPublic == true
                Button(isPublic ? R.string.localizable.toggleToPrivateChannel() : R.string.localizable.toggleToPublicChannel(),
                       systemImage: isPublic ? "lock.fill" : "number") {
                    togglePrivacyTargetIsPublic = !isPublic
                    showTogglePrivacyAlert = true
                }
                .foregroundColor(.Artemis.artemisBlue)

                if channel.isArchived ?? false {
                    Button(R.string.localizable.unarchiveChannelButtonLabel(), systemImage: "archivebox.fill") {
                        viewModel.isLoading = true
                        Task {
                            await viewModel.unarchiveChannel()
                            viewModel.isLoading = false
                        }
                    }
                    .foregroundColor(.Artemis.artemisBlue)
                } else {
                    Button(R.string.localizable.archiveChannelButtonLabel(), systemImage: "archivebox.fill") {
                        viewModel.isLoading = true
                        Task {
                            await viewModel.archiveChannel()
                            viewModel.isLoading = false
                        }
                    }
                    .foregroundColor(.Artemis.artemisBlue)
                }
                if viewModel.canDeleteChannel {
                    Button(R.string.localizable.deleteChannel(), systemImage: "trash.fill", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                    .foregroundColor(.Artemis.badgeDangerColor)
                    .confirmationDialog(R.string.localizable.deleteChannel(), isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                        Button(R.string.localizable.delete(), role: .destructive) {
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

                        Button(R.string.localizable.cancel()) {}
                    } message: {
                        Text(R.string.localizable.confirmDeleteMessage(conversation.baseConversation.conversationName))
                    }
                }
            }
            if viewModel.canLeaveConversation {
                Button(R.string.localizable.leaveConversationButtonLabel(), systemImage: "rectangle.portrait.and.arrow.forward") {
                    showLeaveConfirmation = true
                }
                .foregroundColor(.Artemis.badgeDangerColor)
                .confirmationDialog(R.string.localizable.leaveConversationButtonLabel(), isPresented: $showLeaveConfirmation, titleVisibility: .visible) {
                    Button(R.string.localizable.leave(), role: .destructive) {
                        Task {
                            await viewModel.leave(closing: navigationController)
                        }
                    }
                    Button(R.string.localizable.cancel(), role: .cancel) {}
                } message: {
                    Text(R.string.localizable.confirmLeaveMessage(conversation.baseConversation.conversationName))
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
                    Text(R.string.localizable.noMembersFound())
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
                                        title: R.string.localizable.removeUserButtonLabel(),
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
                                Chip(text: R.string.localizable.moderatorLabel(), backgroundColor: .Artemis.badgeSuccessColor)
                            }
                            if UserSessionFactory.shared.user?.login == member.login {
                                Chip(text: R.string.localizable.youLabel(), backgroundColor: .Artemis.artemisBlue)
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
            Text(R.string.localizable.membersLabel(conversation.baseConversation.numberOfMembers ?? 0))
                .id(MembersSection.id)
        } footer: {
            pageActions
        }
    }

    @ViewBuilder
    func removeUserButton(member: ConversationUser) -> some View {
        if UserSessionFactory.shared.user?.login != member.login,
           viewModel.canRemoveUsers {
            Button(R.string.localizable.removeUserButtonLabel(), systemImage: "person.badge.minus", role: .destructive) {
                removeFromConversation(user: member)
            }
            .foregroundStyle(.red)
        }
    }

    /// Makes the member a moderator or takes the role away, after a confirmation.
    @ViewBuilder
    func moderatorRoleButton(member: ConversationUser) -> some View {
        if viewModel.canGrantModeratorRole(to: member) {
            Button(R.string.localizable.makeModeratorButtonLabel(), systemImage: "shield.lefthalf.filled") {
                moderatorRoleChange = .init(member: member, isModerator: true)
            }
            .tint(.Artemis.artemisBlue)
        } else if viewModel.canRevokeModeratorRole(from: member) {
            Button(R.string.localizable.revokeModeratorButtonLabel(), systemImage: "shield.slash") {
                moderatorRoleChange = .init(member: member, isModerator: false)
            }
            .tint(.orange)
        }
    }

    private func moderatorRoleAction(member: ConversationUser) -> ProfileInfoSheetAction {
        let isGrant = viewModel.canGrantModeratorRole(to: member)
        return ProfileInfoSheetAction(
            title: isGrant ? R.string.localizable.makeModeratorButtonLabel() : R.string.localizable.revokeModeratorButtonLabel(),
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
                Text("\(Image(systemName: "chevron.backward")) \(R.string.localizable.previous())")
                    .onTapGesture {
                        Task {
                            await viewModel.loadPreviousMemberPage()
                        }
                    }
                    .disabled(viewModel.page == 0)
                    .foregroundColor(viewModel.page == 0 ? .Artemis.buttonDisabledColor : .Artemis.artemisBlue)
                Text("\(viewModel.page + 1)")
                Text("\(R.string.localizable.next()) \(Image(systemName: "chevron.forward"))")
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
                Section(R.string.localizable.nameLabel()) {
                    HStack {
                        Text(groupChat.name ?? R.string.localizable.noNameSet())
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
                Section(R.string.localizable.moreInfoLabel()) {
                    if let creator = conversation.baseConversation.creator?.name {
                        Text(R.string.localizable.createdByLabel())
                            .badge(creator)
                    }
                    if let creationDate = conversation.baseConversation.creationDate {
                        Text(R.string.localizable.createdOnLabel())
                            .badge(creationDate.mediumDateShortTime)
                    }
                }
            }
        }
        .onAppear {
            newName = conversation.baseConversation.conversationName
        }
        .alert(R.string.localizable.editNameTitle(), isPresented: $showChangeNameAlert) {
            TextField(R.string.localizable.newNameLabel(), text: $newName)
            Button(R.string.localizable.ok()) {
                viewModel.isLoading = true
                Task {
                    await viewModel.editName(newName: newName)
                }
            }
            Button(R.string.localizable.cancel(), role: .cancel) { }
        }
        .textCase(nil)
    }
}

private extension InfoSection {
    @ViewBuilder var channelSections: some View {
        if let channel = conversation.baseConversation as? Channel {
            Section(R.string.localizable.nameLabel()) {
                HStack {
                    Text(channel.name ?? R.string.localizable.noNameSet())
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
            Section(R.string.localizable.topicLabel()) {
                HStack {
                    Text(channel.topic ?? R.string.localizable.noTopicSet())
                    if channel.hasChannelModerationRights ?? false {
                        Spacer()
                        Button {
                            showChangeTopicAlert = true
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .alert(R.string.localizable.editTopicTitle(), isPresented: $showChangeTopicAlert) {
                            TextField(R.string.localizable.newTopicLabel(), text: $newTopic)
                            Button(R.string.localizable.ok()) {
                                viewModel.isLoading = true
                                Task {
                                    await viewModel.editTopic(newTopic: newTopic)
                                }
                            }
                            Button(R.string.localizable.cancel(), role: .cancel) { }
                        }
                        .textCase(nil)
                    }
                }
            }
            Section(R.string.localizable.description()) {
                HStack {
                    Text(channel.description ?? R.string.localizable.noDescriptionSet())
                    if channel.hasChannelModerationRights ?? false {
                        Spacer()
                        Button {
                            showChangeDescriptionAlert = true
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .alert(R.string.localizable.editDescriptionLabel(), isPresented: $showChangeDescriptionAlert) {
                            TextField(R.string.localizable.newDescriptionLabel(), text: $newDescription)
                            Button(R.string.localizable.ok()) {
                                viewModel.isLoading = true
                                Task {
                                    await viewModel.editDescription(newDescription: newDescription)
                                }
                            }
                            Button(R.string.localizable.cancel(), role: .cancel) {}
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
