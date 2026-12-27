import Common
import Navigation
import SharedModels
import XCTest
@testable import Messages

/// A thread opened by a deep link created its conversation model again whenever its message changed, for example after
/// a reconnect, and the new model did not show the queued replies, although they were still sent.
@MainActor
final class ThreadConversationModelTests: XCTestCase {
    func testTheConversationModelStaysWhenTheMessageChanges() async {
        let model = ThreadPathViewModel(path: ThreadPath(postId: 51,
                                                         conversation: MessagesServiceStub.conversation,
                                                         coursePath: CoursePath(id: 3)),
                                        loader: { _, _, _ in .done(response: Message(id: 51)) },
                                        subscribeToSocket: false)
        let first = model.conversationViewModel(course: MessagesServiceStub.course)

        await model.loadMessage()

        XCTAssertIdentical(model.conversationViewModel(course: MessagesServiceStub.course), first)
    }

    /// A bookmark or a link only knows the id and the name of a channel, so a private one was taken for public.
    func testThreadOfAnIncompleteChannelLoadsWhetherItIsPublic() async {
        for isPublic in [true, false] {
            var channel = Channel(id: 7)
            channel.isPublic = isPublic
            let conversations = [Conversation.channel(conversation: channel)]
            let model = ThreadPathViewModel(path: ThreadPath(postId: 51,
                                                             conversation: .channel(conversation: Channel(id: 7)),
                                                             coursePath: CoursePath(id: 3)),
                                            loader: { _, _, _ in .done(response: Message(id: 51)) },
                                            conversationsLoader: { _ in .done(response: conversations) },
                                            subscribeToSocket: false)
            let conversationModel = model.conversationViewModel(course: MessagesServiceStub.course)
            XCTAssertTrue(conversationModel.conversation.isPrivate)

            await model.loadChannel()

            XCTAssertEqual(conversationModel.conversation.isPrivate, !isPublic)
        }
    }

    func testLoadedChannelDoesNotReplaceANewerUpdate() async {
        var publicChannel = Channel(id: 7)
        publicChannel.isPublic = true
        var privateChannel = Channel(id: 7)
        privateChannel.isPublic = false
        let outdated = [Conversation.channel(conversation: publicChannel)]
        let update = Conversation.channel(conversation: privateChannel)
        let conversationModel = Locked<ConversationViewModel?>(nil)
        let model = ThreadPathViewModel(path: ThreadPath(postId: 51,
                                                         conversation: .channel(conversation: Channel(id: 7)),
                                                         coursePath: CoursePath(id: 3)),
                                        loader: { _, _, _ in .done(response: Message(id: 51)) },
                                        conversationsLoader: { _ in
                                            await MainActor.run { conversationModel.value?.conversation = update }
                                            return .done(response: outdated)
                                        },
                                        subscribeToSocket: false)
        conversationModel.value = model.conversationViewModel(course: MessagesServiceStub.course)

        await model.loadChannel()

        XCTAssertEqual(conversationModel.value?.conversation.isPrivate, true)
    }

    func testThreadOfAKnownChannelLoadsNoConversations() async {
        let model = ThreadPathViewModel(path: ThreadPath(postId: 51,
                                                         conversation: .channel(conversation: .mock),
                                                         coursePath: CoursePath(id: 3)),
                                        loader: { _, _, _ in .done(response: Message(id: 51)) },
                                        conversationsLoader: { _ in
                                            XCTFail("The channel is complete")
                                            return .loading
                                        },
                                        subscribeToSocket: false)

        await model.loadChannel()
    }
}
