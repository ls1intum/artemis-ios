import APIClient
import Common
import Foundation
import SharedModels
@testable import Messages

/// What the read service did, and what it answers. The conversations are those before the server changed their unread
/// state until the test's request arrived, and those after it from then on.
@MainActor
final class ConversationReadCalls {
    var markedCourses: [Int] = []
    var unreadMarks: [UnreadMark] = []
    var messages: DataState<[Message]> = .loading
    var gate: NotificationMuteActionTests.Gate?
    /// Holds back the answer when the conversations are loaded; the answer is what the server knew when asked.
    var listGate: NotificationMuteActionTests.Gate?
    /// Holds back the answer when the messages of a conversation are loaded.
    var messagesGate: NotificationMuteActionTests.Gate?

    let before: [Conversation]
    let after: [Conversation]
    let isOffline: Bool

    struct UnreadMark: Equatable {
        let courseId: Int
        let conversationId: Int64
        let messageId: Int64
    }

    init(before: [Conversation], after: [Conversation], isOffline: Bool = false) {
        self.before = before
        self.after = after
        self.isOffline = isOffline
    }

    func mark(course: Int) -> NetworkResponse {
        markedCourses.append(course)
        return isOffline ? .failure(error: UserFacingError(title: "Offline")) : .success
    }

    func mark(_ mark: UnreadMark) -> NetworkResponse {
        unreadMarks.append(mark)
        return isOffline ? .failure(error: UserFacingError(title: "Offline")) : .success
    }

    /// The conversations marked as read, in the order of the requests, and the server's answer to each request. A
    /// request without an answer of its own succeeds; one with a gate waits until the test opens it.
    var readConversations: [Int64] = []
    var readAnswers: [(gate: NotificationMuteActionTests.Gate?, result: NetworkResponse)] = []
    /// Runs inside each read request, for example to see which login session the request belongs to.
    var onRead: (@MainActor () async -> Void)?

    func read(_ conversationId: Int64) async -> NetworkResponse {
        let index = readConversations.count
        readConversations.append(conversationId)
        await onRead?()
        guard index < readAnswers.count else {
            return .success
        }
        await readAnswers[index].gate?.pass()
        return readAnswers[index].result
    }

    var conversations: DataState<[Conversation]> {
        let isChanged = !markedCourses.isEmpty || !unreadMarks.isEmpty
        return .done(response: isChanged && !isOffline ? after : before)
    }
}

/// Answers the requests that mark conversations as read or unread, load the conversations and their messages, and nothing else.
struct ConversationReadService: MessagesService {
    let calls: ConversationReadCalls

    func markAllConversationsAsRead(for courseId: Int) async -> NetworkResponse {
        await calls.gate?.pass()
        return await calls.mark(course: courseId)
    }

    func getConversations(for courseId: Int) async -> DataState<[Conversation]> {
        let conversations = await calls.conversations
        await calls.listGate?.pass()
        return conversations
    }
    func updateIsConversationFavorite(for courseId: Int, and conversationId: Int64, isFavorite: Bool) async -> NetworkResponse { .loading }
    func updateIsConversationMuted(for courseId: Int, and conversationId: Int64, isMuted: Bool) async -> NetworkResponse { .loading }
    func updateIsConversationHidden(for courseId: Int, and conversationId: Int64, isHidden: Bool) async -> NetworkResponse { .loading }
    func markConversationAsRead(for courseId: Int, and conversationId: Int64) async -> NetworkResponse {
        await calls.read(conversationId)
    }
    func markMessageAsUnread(for courseId: Int, conversationId: Int64, messageId: Int64) async -> NetworkResponse {
        await calls.mark(.init(courseId: courseId, conversationId: conversationId, messageId: messageId))
    }
    func grantChannelModeratorRole(for courseId: Int, channelId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func revokeChannelModeratorRole(for courseId: Int, channelId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func getMessages(for courseId: Int, and conversationId: Int64, filter: MessageRequestFilter, page: Int) async -> DataState<[Message]> {
        await calls.messagesGate?.pass()
        return await calls.messages
    }
    func searchMessages(for courseId: Int, channelIds: [Int64], searchTerm: String) async -> DataState<[Message]> { .loading }
    func getMessage(with messageId: Int64, for courseId: Int, and conversationId: Int64) async -> DataState<Message> { .loading }
    func sendMessage(for courseId: Int, conversation: Conversation, content: String, hasForwardedMessages: Bool?) async -> DataState<Message> { .loading }
    func sendAnswerMessage(for courseId: Int, message: Message, content: String) async -> NetworkResponse { .loading }
    func uploadFile(for courseId: Int, and conversationId: Int64, file: Data, filename: String, mimeType: String) async -> DataState<String> { .loading }
    func downloadFile(at url: URL) async -> DataState<Data> { .loading }
    func deleteMessage(for courseId: Int, messageId: Int64) async -> NetworkResponse { .loading }
    func deleteAnswerMessage(for courseId: Int, anserMessageId: Int64) async -> NetworkResponse { .loading }
    func updateMessageDisplayPriority(for courseId: Int64, messageId: Int64, displayPriority: DisplayPriority) async -> DataState<any BaseMessage> { .loading }
    func editMessage(for courseId: Int, message: Message) async -> NetworkResponse { .loading }
    func editAnswerMessage(for courseId: Int, answerMessage: AnswerMessage) async -> NetworkResponse { .loading }
    func addReactionToAnswerMessage(for courseId: Int, answerMessage: AnswerMessage, emojiId: String) async -> NetworkResponse { .loading }
    func addReactionToMessage(for courseId: Int, message: Message, emojiId: String) async -> NetworkResponse { .loading }
    func removeReactionFromMessage(for courseId: Int, reaction: Reaction) async -> NetworkResponse { .loading }
    func getChannelsOverview(for courseId: Int) async -> DataState<[Channel]> { .loading }
    func getChannelsPublicOverview(for courseId: Int) async -> DataState<[ChannelIdAndNameDTO]> { .loading }
    func addMembersToChannel(for courseId: Int, channelId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func removeMembersFromChannel(for courseId: Int, channelId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func addMembersToGroupChat(for courseId: Int, groupChatId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func removeMembersFromGroupChat(for courseId: Int, groupChatId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func createChannel(for courseId: Int, name: String, description: String?, traits: ConversationTraits) async -> DataState<Channel> { .loading }
    func searchForUsers(for courseId: Int, searchText: String, roles: Set<UserSearchRole>) async -> DataState<[ConversationUser]> { .loading }
    func createGroupChat(for courseId: Int, usernames: [String]) async -> DataState<GroupChat> { .loading }
    func createOneToOneChat(for courseId: Int, username: String) async -> DataState<OneToOneChat> { .loading }
    func createOneToOneChat(for courseId: Int, userId: Int) async -> DataState<OneToOneChat> { .loading }
    func getMembersOfConversation(for courseId: Int, conversationId: Int64, searchText: String, page: Int) async -> DataState<[ConversationUser]> { .loading }
    func archiveChannel(for courseId: Int, channelId: Int64) async -> NetworkResponse { .loading }
    func unarchiveChannel(for courseId: Int, channelId: Int64) async -> NetworkResponse { .loading }
    func editConversation(for courseId: Int, conversation: Conversation, newName: String?, newTopic: String?, newDescription: String?) async -> DataState<Conversation> { .loading }
    func getUnresolvedChannelIds(for courseId: Int, and channelIds: [Int64]) async -> DataState<[Int64]> { .loading }
    func deleteChannel(for courseId: Int, channelId: Int64) async -> NetworkResponse { .loading }
    func toggleChannelPrivacy(for courseId: Int, channelId: Int64) async -> NetworkResponse { .loading }
    func addSavedPost(with postId: Int64, of type: PostType) async -> NetworkResponse { .loading }
    func getSavedPosts(for courseId: Int, status: SavedPostStatus) async -> DataState<[SavedPostDTO]> { .loading }
    func updateSavedPostStatus(for postId: Int64, with type: PostType, status: SavedPostStatus) async -> NetworkResponse { .loading }
    func deleteSavedPost(with postId: Int64, of type: PostType) async -> NetworkResponse { .loading }
    func getForwardedMessages(for postIds: [Int64], courseId: Int) async -> DataState<[ForwardedMessagesGroupDTO]> { .loading }
    func forwardMessage(sourceId: Int64, sourceType: PostType, destinationId: Int64) async -> DataState<ForwardedMessageDTO> { .loading }
}
