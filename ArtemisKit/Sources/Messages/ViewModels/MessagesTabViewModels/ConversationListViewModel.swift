//
//  ConversationListViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 18.12.24.
//

import Common
import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

@Observable
@MainActor
class ConversationListViewModel {
    let parentViewModel: MessagesAvailableViewModel

    var filter: ConversationFilter = .all {
        didSet {
            if filter != oldValue {
                filterChanged()
            }
        }
    }

    var conversations: [Conversation]

    var unreadChats = [BaseConversation]()
    var favoriteConversations = [BaseConversation]()
    var channels = [Channel]()
    var exercises = [Channel]()
    var lectures = [Channel]()
    var exams = [Channel]()
    var groupChats = [GroupChat]()
    var oneToOneChats = [OneToOneChat]()
    var hiddenConversations = [BaseConversation]()

    var unresolvedIds = [Int64]()
    var showUnresolvedLoadingIndicator = false
    var allChannelsResolved = false

    @ObservationIgnored private var conversationsTask: Task<Void, Never>?
    private let messagesService: MessagesService

    init(parentViewModel: MessagesAvailableViewModel,
         conversations: [Conversation],
         messagesService: MessagesService = MessagesServiceFactory.shared) {
        self.parentViewModel = parentViewModel
        self.conversations = conversations
        self.messagesService = messagesService
        trackConversationUpdates()
        updateConversations()
    }

    deinit {
        conversationsTask?.cancel()
    }

    /// Shows the conversations of the new filter, or loads the unresolved channels first.
    private func filterChanged() {
        if filter == .unresolved {
            Task {
                await loadUnresolvedChannels()
            }
            return
        }
        withAnimation {
            updateConversations()
        }
    }

    /// Applies the conversations that `parentViewModel` loads or updates.
    private func trackConversationUpdates() {
        let updates = Observations { [parentViewModel] in
            parentViewModel.allConversations.value
        }
        conversationsTask = Task { [weak self] in
            for await newValue in updates {
                guard let self else {
                    return
                }
                // Every new value is taken: `Conversation ==` ignores fields the list shows, such as the mute state.
                guard let newValue else {
                    continue
                }
                withAnimation {
                    self.conversations = newValue
                    self.updateConversations()
                }
            }
        }
    }

    /// Update list of conversations to show correct ones
    private func updateConversations() {
        updateFilter()

        let all = conversations.map { $0.baseConversation }
        let notHidden = all.filter { !($0.isHidden ?? false) }
        let unreadChatList = ConversationListOrder.unreadChats(in: notHidden)
        let unreadChatIds = Set(unreadChatList.map { $0.id })
        // Sections keep the order of this list, so that unread conversations come first in each of them.
        let listed = ConversationListOrder
            .unreadFirst(notHidden.filter { !unreadChatIds.contains($0.id) })
            .filter { filter.matches($0, viewModel: self) }

        unreadChats = unreadChatList.filter { filter.matches($0, viewModel: self) }
        favoriteConversations = listed.filter { $0.isFavorite ?? false }
        channels = channels(of: .general, in: listed)
        exercises = channels(of: .exercise, in: listed)
        lectures = channels(of: .lecture, in: listed)
        exams = channels(of: .exam, in: listed)
        groupChats = listed.compactMap { $0 as? GroupChat }
        oneToOneChats = listed.compactMap { $0 as? OneToOneChat }

        hiddenConversations = ConversationListOrder
            .unreadFirst(all.filter { $0.isHidden ?? false })
            .filter { filter.matches($0, viewModel: self) }
    }

    private func channels(of subType: ChannelSubType, in conversations: [any BaseConversation]) -> [Channel] {
        conversations
            .compactMap { $0 as? Channel }
            .filter { ($0.subType ?? .general) == subType }
    }

    /// Reset filter to all if there are no more matches
    private func updateFilter() {
        // Turn off filter if no matches exist
        if filter != .all && filter != .unresolved && !conversations.contains(where: { conversation in
            filter.matches(conversation.baseConversation, viewModel: self)
        }) {
            filter = .all
        }
    }

    func loadUnresolvedChannels() async {
        showUnresolvedLoadingIndicator = true
        let courseWideChannelIds = conversations
            .compactMap { $0.baseConversation as? Channel }
            .filter { !($0.isAnnouncementChannel ?? false) && $0.isCourseWide ?? false }
            .map { $0.id }

        let response = await messagesService.getUnresolvedChannelIds(for: parentViewModel.courseId, and: courseWideChannelIds)
        showUnresolvedLoadingIndicator = false
        switch response {
        case .done(let ids):
            unresolvedIds = ids
            withAnimation {
                allChannelsResolved = unresolvedIds.isEmpty
                updateConversations()
            }
        default:
            // In case of error, we can't display anything meaningful
            filter = .all
        }
    }
}

enum ConversationFilter: FilterPicker {

    case all, unread, recent, unresolved

    var displayName: String {
        return switch self {
        case .all:
            R.string.localizable.allFilter()
        case .unread:
            R.string.localizable.unreadFilter()
        case .recent:
            R.string.localizable.recentFilter()
        case .unresolved:
            R.string.localizable.unresolvedFilter()
        }
    }

    var iconName: String {
        return switch self {
        case .all:
            "tray.2"
        case .unread:
            "app.badge"
        case .recent:
            "clock"
        case .unresolved:
            "questionmark.circle"
        }
    }

    var selectedColor: Color {
        return switch self {
        case .all:
            Color.blue
        case .unread:
            Color.indigo
        case .recent:
            Color.orange
        case .unresolved:
            Color.green
        }
    }

    var id: Int {
        hashValue
    }

    @MainActor
    func matches(_ conversation: BaseConversation, viewModel: ConversationListViewModel) -> Bool {
        switch self {
        case .all:
            true
        case .unread:
            conversation.unreadMessagesCount ?? 0 > 0
        case .recent:
            isRecent(channel: conversation)
        case .unresolved:
            viewModel.unresolvedIds.contains(conversation.id)
        }
    }

    private func isRecent(channel: BaseConversation) -> Bool {
        guard let channel = channel as? Channel else {
            return false
        }

        let dateStart = Date.now.addingTimeInterval(-5 * 24 * 60 * 60)
        let dateEnd = Date.now.addingTimeInterval(10 * 24 * 60 * 60)
        let range = dateStart...dateEnd

        if channel.subType == .exercise || channel.subType == .lecture {
            let start = channel.subTypeReferenceStartDate ?? .distantPast
            let end = channel.subTypeReferenceEndDate ?? .distantFuture
            return range.contains(start) || range.contains(end)
        }

        return false
    }
}
