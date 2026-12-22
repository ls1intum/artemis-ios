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
}
