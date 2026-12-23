import SharedModels
import XCTest
@testable import Messages
@testable import Navigation

/// What has to be confirmed before a file of a message is shared depends on where it comes from.
final class ShareOriginTests: XCTestCase {
    private func file(_ path: String) throws -> URL {
        try XCTUnwrap(URL(string: "https://artemis.example.com/api/core/files/\(path)"))
    }

    func testFilesAndImagesOfPrivateConversationsArePrivate() throws {
        var privateChannel = Channel.mock
        privateChannel.isPublic = false
        let conversations: [Conversation] = [
            .oneToOneChat(conversation: OneToOneChat(id: 1)),
            .groupChat(conversation: GroupChat(id: 1)),
            .channel(conversation: privateChannel)
        ]

        for conversation in conversations {
            XCTAssertEqual(conversation.shareOrigin, .privateConversation)
            XCTAssertEqual(conversation.shareOrigin(of: try file("courses/3/conversations/1/notes.pdf")), .privateConversation)
        }
    }

    func testFilesAndImagesOfPublicChannelsNeedNoQuestion() throws {
        let channel = Conversation.channel(conversation: .mock)

        XCTAssertEqual(channel.shareOrigin, .publicConversation)
        XCTAssertEqual(channel.shareOrigin(of: try file("courses/3/conversations/1/notes.pdf")), .publicConversation)
    }

    func testLinkedLectureFileStaysCourseMaterial() throws {
        for conversation in [Conversation.channel(conversation: .mock), .oneToOneChat(conversation: OneToOneChat(id: 1))] {
            XCTAssertEqual(conversation.shareOrigin(of: try file("attachments/lecture/5/slides.pdf")), .courseMaterial)
            XCTAssertEqual(conversation.shareOrigin(of: try file("slides/7")), .courseMaterial)
            XCTAssertEqual(conversation.shareOrigin(of: try file("%73lides/7")), .courseMaterial)
        }
    }
}
