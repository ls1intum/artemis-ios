import APIClient
import Common
import Foundation
import SharedModels
@testable import Messages

/// What the member search of the info sheet asked the server for, and the members the server answers with for each
/// question. A test holds the answer to a search text back with a gate to decide in which order the answers arrive.
@MainActor
final class MemberSearchCalls {
    struct Query: Hashable {
        let searchText: String
        let page: Int
    }

    var queries: [Query] = []
    var results: [Query: [ConversationUser]] = [:]
    var gates: [String: NotificationMuteActionTests.Gate] = [:]
    /// Holds back the answer to one page of one search, before any gate for the search as a whole.
    var pageGates: [Query: NotificationMuteActionTests.Gate] = [:]
    /// The conversations the user asked to be removed from, and the server's answer to it.
    var removals: [Int64] = []
    var removalResult: NetworkResponse = .success
    /// Runs when the server has removed the user, before the answer arrives.
    var onRemoval: (() -> Void)?

    func remove(from conversationId: Int64) -> NetworkResponse {
        removals.append(conversationId)
        onRemoval?()
        return removalResult
    }

    /// The server answers with the members as they were when the request arrived, even if the answer is held back.
    func answer(_ query: Query) async -> DataState<[ConversationUser]> {
        queries.append(query)
        let found = results[query] ?? []
        if let gate = pageGates[query] ?? gates[query.searchText] {
            await gate.pass()
        }
        return .done(response: found)
    }
}

/// Answers the member requests, including the user's own removal when leaving, and nothing else.
struct MemberSearchService: MessagesService {
    let calls: MemberSearchCalls
    /// Answers the search for people of the course.
    var onUserSearch: (@MainActor (Set<UserSearchRole>) async -> [ConversationUser])?

    func getMembersOfConversation(for courseId: Int, conversationId: Int64, searchText: String, page: Int) async -> DataState<[ConversationUser]> {
        await calls.answer(.init(searchText: searchText, page: page))
    }

    func grantChannelModeratorRole(for courseId: Int, channelId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func revokeChannelModeratorRole(for courseId: Int, channelId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func getConversations(for courseId: Int) async -> DataState<[Conversation]> { .loading }
    func updateIsConversationFavorite(for courseId: Int, and conversationId: Int64, isFavorite: Bool) async -> NetworkResponse { .loading }
    func updateIsConversationMuted(for courseId: Int, and conversationId: Int64, isMuted: Bool) async -> NetworkResponse { .loading }
    func updateIsConversationHidden(for courseId: Int, and conversationId: Int64, isHidden: Bool) async -> NetworkResponse { .loading }
    func markConversationAsRead(for courseId: Int, and conversationId: Int64) async -> NetworkResponse { .loading }
    func markMessageAsUnread(for courseId: Int, conversationId: Int64, messageId: Int64) async -> NetworkResponse { .loading }
    func markAllConversationsAsRead(for courseId: Int) async -> NetworkResponse { .loading }
    func getMessages(for courseId: Int, and conversationId: Int64, filter: MessageRequestFilter, page: Int) async -> DataState<[Message]> { .loading }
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
    func removeMembersFromChannel(for courseId: Int, channelId: Int64, usernames: [String]) async -> NetworkResponse {
        await calls.remove(from: channelId)
    }
    func addMembersToGroupChat(for courseId: Int, groupChatId: Int64, usernames: [String]) async -> NetworkResponse { .loading }
    func removeMembersFromGroupChat(for courseId: Int, groupChatId: Int64, usernames: [String]) async -> NetworkResponse {
        await calls.remove(from: groupChatId)
    }
    func createChannel(for courseId: Int, name: String, description: String?, traits: ConversationTraits) async -> DataState<Channel> { .loading }
    func searchForUsers(for courseId: Int, searchText: String, roles: Set<UserSearchRole>) async -> DataState<[ConversationUser]> {
        guard let onUserSearch else { return .loading }
        return .done(response: await onUserSearch(roles))
    }
    func createGroupChat(for courseId: Int, usernames: [String]) async -> DataState<GroupChat> { .loading }
    func createOneToOneChat(for courseId: Int, username: String) async -> DataState<OneToOneChat> { .loading }
    func createOneToOneChat(for courseId: Int, userId: Int) async -> DataState<OneToOneChat> { .loading }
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
