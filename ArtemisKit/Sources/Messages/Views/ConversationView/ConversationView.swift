//
//  ConversationView.swift
//  
//
//  Created by Sven Andabaka on 05.04.23.
//

import ArtemisMarkdown
import Common
import DesignLibrary
import Navigation
import SharedModels
import SwiftUI
import Extensions

public struct ConversationView: View {

    @LazyViewModel var viewModel: ConversationViewModel
    @State private var scrollPosition: Int64?
    @State private var isMessageSearchPresented = false
    @State private var linkQuestion = PrivateShareQuestion<SharedWebLink>()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var searchButton: some View {
        Button(.searchConversationMessages, systemImage: "magnifyingglass") {
            isMessageSearchPresented = true
        }
    }

    var dailyMessages: [(key: Date?, value: [Message])] {
        Dictionary(grouping: viewModel.messages, by: \.rawValue.creationDate?.startOfDay)
            .sorted {
                if let lhs = $0.key, let rhs = $1.key {
                    return lhs.compare(rhs) == .orderedAscending
                } else {
                    return false
                }
            }
            .map { key, messages in
                (key, messages.sortedByCreationDate())
            }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if viewModel.messages.isEmpty && viewModel.offlineMessages.isEmpty {
                ScrollView {
                    // The messages are not missing for as long as they are loading.
                    if !viewModel.isLoadingMessages {
                        ContentUnavailableView(
                            String(localized: .noMessages),
                            systemImage: "bubble.right",
                            description: viewModel.emptyStateDescription.map { Text($0) }
                        )
                    }
                }
                .defaultScrollAnchor(.center)
                .scrollDismissesKeyboard(.interactively)
            } else {
                ScrollViewReader { value in
                    ScrollView {
                        PullToRefresh(coordinateSpaceName: "pullToRefresh") {
                            await viewModel.loadEarlierMessages()
                        }
                        VStack(alignment: .leading) {
                            ForEach(dailyMessages, id: \.key) { dailyMessage in
                                if let day = dailyMessage.key {
                                    ConversationDaySection(viewModel: viewModel, day: day, messages: dailyMessage.value)
                                }
                            }
                            ConversationOfflineSection(viewModel)
                                // Force re-evaluation, when offline messages change.
                                .id(viewModel.offlineMessages)
                            Spacer()
                                .id("bottom")
                        }
                    }
                    .scrollEdgeEffectStyle(.soft, for: .vertical)
                    .coordinateSpace(name: "pullToRefresh")
                    .defaultScrollAnchor(.bottom)
                    .scrollPosition(id: $scrollPosition, anchor: .bottom)
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: viewModel.messages, initial: true) {
                        if let id = viewModel.shouldScrollToId.flatMap(Int64.init) {
                            withAnimation {
                                // SwiftUI resolves this identity after laying out the updated rows.
                                scrollPosition = id
                            }
                            viewModel.shouldScrollToId = nil
                        }
                    }
                    .animation(.default, value: viewModel.selectedMessageId)
                    .onChange(of: viewModel.messageToRevealActionsOf) { _, messageId in
                        if let messageId {
                            viewModel.messageToRevealActionsOf = nil
                            Task {
                                // A scroll while the menu is still being inserted is dropped, so wait for the insertion
                                // animation (0.35 s by default) to finish. The sleep only throws when the task is
                                // cancelled, and then there is nothing to scroll to anyway.
                                try? await Task.sleep(for: .milliseconds(450))
                                guard viewModel.selectedMessageId == messageId else { return }
                                // Make sure context menu is on screen
                                withAnimation {
                                    value.scrollTo(MessageActionsScrollTarget(messageId: messageId), anchor: .bottom)
                                }
                            }
                        }
                    }
                }
            }
        }
        .connectionStatusBar(dataStatus: viewModel.dataStatus, retry: viewModel.retryReconcile)
        .safeAreaBar(edge: .bottom) {
            if viewModel.isAllowedToPost {
                SendMessageView(viewModel: viewModel.makeMessageComposer())
            }
        }
        .loadingIndicator(isLoading: $viewModel.isLoadingMessages)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    viewModel.isConversationInfoSheetPresented = true
                } label: {
                    HStack(alignment: .center, spacing: .m) {
                        viewModel.conversation.baseConversation.icon?
                            .scaledToFit()
                            .frame(height: 20)
                        VStack(alignment: .leading, spacing: .xxs) {
                            HStack(alignment: .center, spacing: .m) {
                                Text(viewModel.conversation.baseConversation.conversationName)
                                    .lineLimit(1)
                                    .fontWeight(.semibold)
                                    .frame(maxWidth: 150)
                                Image(systemName: "chevron.forward")
                                    .font(.caption2)
                                    .offset(x: -4, y: 1)
                            }
                            if let memberCount = viewModel.conversation.baseConversation.numberOfMembers,
                               !(viewModel.conversation.baseConversation is OneToOneChat) {
                                Text(String(localized: .numberOfMembers(memberCount)))
                                    .font(.caption2)
                            }
                        }
                    }
                    .padding(.leading, .m)
                    .foregroundStyle(Color.Artemis.primaryLabel)
                }
            }
            // On an iPhone, there is no space for a second button next to the title.
            if horizontalSizeClass == .regular {
                ToolbarItem(placement: .topBarTrailing) {
                    searchButton
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        viewModel.isConversationInfoSheetPresented = true
                    } label: {
                        Label(.details, systemImage: "info")
                    }
                    if horizontalSizeClass != .regular {
                        searchButton
                    }
                    ConversationShareButton(viewModel: viewModel, question: $linkQuestion)
                    Picker(selection: $viewModel.filter.selectedFilter) {
                        Text(.allFilter)
                            .tag("all")
                        ForEach(viewModel.filter.filters, id: \.self) { filter in
                            Text(filter.displayName)
                                .tag(filter.name)
                        }
                    } label: {
                        Label(.filterMessages,
                              systemImage: "line.3.horizontal.decrease")
                        if let filter = viewModel.filter.filters.first(where: \.enabled) {
                            Text(filter.displayName)
                        }
                    }
                    .pickerStyle(.menu)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(viewModel.filter.selectedFilter != "all" ? .blue : .primary)
                        .symbolVariant(viewModel.filter.selectedFilter != "all" ? .fill : .none)
                }
                .privateShareQuestion($linkQuestion) { ConversationShareLink(link: $0, title: .share) }
            }
        }
        .reportsVisibleCommunication(.conversation(id: viewModel.conversation.id))
        .sheet(isPresented: $viewModel.isConversationInfoSheetPresented) {
            ConversationInfoSheetView(course: viewModel.course, conversation: $viewModel.conversation,
                                      membershipRevision: viewModel.membershipRevision)
        }
        .sheet(isPresented: $isMessageSearchPresented) {
            ConversationMessageSearchView(
                viewModel: ConversationMessageSearchViewModel(course: viewModel.course, conversation: viewModel.conversation))
        }
        .onDisappear {
            viewModel.saveContext()
            Task {
                await viewModel.removeAssociatedNotifications()
            }
        }
        .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
        .closesWhenMembershipEnds(of: viewModel)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension ConversationView {
    init(course: CourseForOverviewDTO, conversation: Conversation, filterToUnresolved: Bool = false) {
        self.init(viewModel: ConversationViewModel(course: course, conversation: conversation, defaultFilter: .init(filterToUnresolved: filterToUnresolved)))
    }
}

private struct PullToRefresh: View {

    var coordinateSpaceName: String
    var onRefresh: () async -> Void

    @State var needRefresh = false

    var body: some View {
        GeometryReader { geo in
            if geo.frame(in: .named(coordinateSpaceName)).midY > 50 {
                Spacer()
                    .onAppear {
                        needRefresh = true
                        Task {
                            await onRefresh()
                            needRefresh = false
                        }
                    }
            }
            HStack {
                Spacer()
                if needRefresh {
                    ProgressView()
                } else {
                    EmptyView()
                }
                Spacer()
            }
        }
        .padding(.top, -50)
    }
}

#Preview {
    ConversationView(
        viewModel: ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesService: MessagesServiceStub())
    )
}
