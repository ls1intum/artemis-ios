import Common
import SharedModels
import UserStore
import XCTest
@testable import Messages
@testable import Navigation

/// What a message gives to other apps: its text without Artemis markup, its web link and the links in it.
@MainActor
final class MessageShareTests: XCTestCase {
    private let serverURL = URL(string: "https://artemis.example.org/")

    private func webLinks() throws -> ArtemisWebLinks {
        ArtemisWebLinks(serverURL: try XCTUnwrap(serverURL))
    }

    private func segments(_ markdown: String) throws -> MessageSegments {
        MessageSegments(markdown: markdown, courseId: 3, webLinks: try webLinks())
    }

    private func text(_ markdown: String) throws -> String {
        try segments(markdown).readableText
    }

    private func links(_ markdown: String) throws -> [String] {
        try segments(markdown).links.map(\.absoluteString)
    }

    // MARK: References

    func testExerciseReferenceBecomesItsTitleAndWebLink() throws {
        for tag in ["programming", "modeling", "quiz", "text", "file-upload"] {
            XCTAssertEqual(try text("See [\(tag)]Sort (hard)(/courses/3/exercises/12)[/\(tag)]!"),
                           "See Sort (hard) (https://artemis.example.org/courses/3/exercises/12)!")
        }
    }

    func testLectureFaqAndChannelReferencesBecomeTheirTitleAndWebLink() throws {
        XCTAssertEqual(try text("[lecture]Intro(/courses/3/lectures/7)[/lecture]"),
                       "Intro (https://artemis.example.org/courses/3/lectures/7)")
        XCTAssertEqual(try text("[faq]Deadlines(/courses/3/faq?faqId=5)[/faq]"),
                       "Deadlines (https://artemis.example.org/courses/3/faq?faqId=5)")
        XCTAssertEqual(try text("[channel]general(275)[/channel]"),
                       "#general (https://artemis.example.org/courses/3/communication?conversationId=275)")
    }

    func testMentionBecomesTheName() throws {
        XCTAssertEqual(try text("Hi [user]Ada Lovelace(ada)[/user]!"), "Hi @Ada Lovelace!")
    }

    func testLectureContentReferenceBecomesItsName() throws {
        XCTAssertEqual(try text("[attachment]Slides.pdf(lecture/7/slides.pdf)[/attachment]"), "Slides.pdf")
        XCTAssertEqual(try text("[lecture-unit]Unit 1(attachment-unit/8/unit(draft).pdf)[/lecture-unit]"), "Unit 1")
        XCTAssertEqual(try text("[slide]Page 3(#42)[/slide]"), "Page 3")
    }

    func testReferencesOnOneLineStayApart() throws {
        XCTAssertEqual(try text("[user]Ada(ada)[/user] [user]Bob(bob)[/user] [channel]a(1)[/channel]"),
                       "@Ada @Bob #a (https://artemis.example.org/courses/3/communication?conversationId=1)")
    }

    func testTextThatOnlyLooksLikeAReferenceStaysAsItIs() throws {
        for markdown in [
            "[programming]Sort(https://example.com)[/programming]",
            "[channel]general(abc)[/channel]",
            "[user]Ada[/user]",
            "[user]Ada(ada)\n[/user]",
            "[user]Ada(ada)",
            "[unknown]Ada(ada)[/unknown]"
        ] {
            XCTAssertEqual(try text(markdown), markdown)
        }
    }

    // MARK: Markdown links

    func testMarkdownLinkBecomesItsLabelAndURL() throws {
        XCTAssertEqual(try text("See [docs](https://example.org/a), [more](<https://example.org/b> \"Title\")."),
                       "See docs (https://example.org/a), more (https://example.org/b).")
        XCTAssertEqual(try text("[Foo](https://en.wikipedia.org/wiki/Foo_(bar))"), "Foo (https://en.wikipedia.org/wiki/Foo_(bar))")
        XCTAssertEqual(try text("![Logo](https://example.org/logo.png)"), "Logo (https://example.org/logo.png)")
    }

    func testMarkdownLinkWithoutItsOwnLabelBecomesTheURL() throws {
        XCTAssertEqual(try text("[https://example.org/a](https://example.org/a)"), "https://example.org/a")
        XCTAssertEqual(try text("[](https://example.org/a)"), "https://example.org/a")
    }

    func testRelativeLinkIsResolvedAgainstTheServer() throws {
        XCTAssertEqual(try text("[here](/courses/3/exercises/12)"), "here (https://artemis.example.org/courses/3/exercises/12)")
        XCTAssertEqual(try text("[notes.pdf](/api/core/files/a/my notes.pdf)"),
                       "notes.pdf (https://artemis.example.org/api/core/files/a/my%20notes.pdf)")
    }

    func testBracketsWithoutALinkStayAsTheyAre() throws {
        for markdown in [#"\[a](https://example.org)"#, "[a] (b)", "[a](b c)", "[a](https://example.org", "- [ ] task", "[a]()"] {
            XCTAssertEqual(try text(markdown), markdown)
        }
    }

    // MARK: Code and other markdown

    func testCodeKeepsItsContent() throws {
        for markdown in [
            "Use `[a](https://example.org/a)` and `[user]Ada(ada)[/user]`",
            "``a ` [b](https://example.org/b)``",
            "```swift\n[b](https://example.org/b)\n[user]Ada(ada)[/user]\n```",
            "~~~\n[b](https://example.org/b)\n```\n[b](https://example.org/b)",
            "**bold** _italic_\n- item"
        ] {
            XCTAssertEqual(try text(markdown), markdown)
        }
    }

    func testLinkAfterCodeIsRewritten() throws {
        XCTAssertEqual(try text("```\ncode\n```\n[b](https://example.org/b)"), "```\ncode\n```\nb (https://example.org/b)")
        XCTAssertEqual(try text("``a [b](https://example.org/b)`"), "``a b (https://example.org/b)`")
        XCTAssertEqual(try text("a ` b\n\n[b](https://example.org/b) ` c"), "a ` b\n\nb (https://example.org/b) ` c")
    }

    // MARK: Links in the message

    func testLinksAndReferencesAreListedInTheirOrder() throws {
        XCTAssertEqual(
            try links("https://example.com/a. [programming]Sort(/courses/3/exercises/12)[/programming] [docs](https://example.com/b) "
                          + "[channel]general(275)[/channel] <https://example.com/c>"),
            ["https://example.com/a", "https://artemis.example.org/courses/3/exercises/12", "https://example.com/b",
             "https://artemis.example.org/courses/3/communication?conversationId=275", "https://example.com/c"])
    }

    func testLinkAfterAnOpenBracketIsListed() throws {
        XCTAssertEqual(try links("[a (b [docs](https://example.com/a_(b))"), ["https://example.com/a_(b)"])
        XCTAssertEqual(try links("\\[x](https://example.com/a)"), ["https://example.com/a"])
        XCTAssertEqual(try share(message(String(repeating: "[", count: 5000))).links, [])
    }

    func testReferenceThatIsNotClosedOnItsLineStaysText() throws {
        XCTAssertEqual(try share(message("[user]Ada(ada)\n[user]Bob(bob)[/user]")).text?.hasPrefix("[user]Ada(ada)\n@Bob\n"), true)
    }

    func testAtMostFiveDifferentLinksAreListed() throws {
        let markdown = "https://example.com/1 [again](https://example.com/1) "
            + (2...8).map { "[x](https://example.com/\($0))" }.joined(separator: " ")

        XCTAssertEqual(try share(message(markdown)).links.map(\.absoluteString), (1...5).map { "https://example.com/\($0)" })
    }

    func testBareLinkKeepsItsParentheses() throws {
        XCTAssertEqual(try links("(see https://en.wikipedia.org/wiki/Foo_(bar))"), ["https://en.wikipedia.org/wiki/Foo_(bar)"])
    }

    func testCodeFilesMentionsAndOtherSchemesAreNotListed() throws {
        XCTAssertEqual(try links("`https://example.com/a` [user]Ada(ada)[/user] [slide]Page 3(#42)[/slide] [mail](mailto:a@example.com)"), [])
        XCTAssertEqual(try links("![a.png](/api/core/files/a.png) [b.pdf](/api/core/files/b.pdf) ![c](https://example.com/c.png)"), [])
        XCTAssertEqual(try links("https://artemis.example.org/api/core/files/b.pdf"), [])
    }

    // MARK: Message

    private func share(_ message: BaseMessage, threadMessageId: Int64? = nil, in conversation: Conversation? = nil) throws -> MessageShare {
        MessageShare(message: message,
                     threadMessageId: threadMessageId,
                     conversation: conversation ?? .channel(conversation: .mock),
                     courseId: 3,
                     webLinks: try webLinks())
    }

    private func message(_ content: String?) -> Message {
        var message = Message(id: 51)
        message.content = content
        return message
    }

    func testMessageSharesItsTextAndLink() throws {
        let share = try share(message("Hi [user]Ada(ada)[/user]\n"))

        XCTAssertEqual(share.text, "Hi @Ada\n\nhttps://artemis.example.org/courses/3/communication?conversationId=1&focusPostId=51")
        XCTAssertEqual(share.link?.absoluteString, "https://artemis.example.org/courses/3/communication?conversationId=1&focusPostId=51")
        XCTAssertEqual(share.subject, "Announcements")
    }

    func testAnswerSharesTheLinkToItsThread() throws {
        var answer = AnswerMessage(id: 60)
        answer.content = "Yes"

        let share = try share(answer, threadMessageId: 51)

        let link = "https://artemis.example.org/courses/3/communication?conversationId=1&focusPostId=51"
            + "&openThreadOnFocus=1&messageId=51&focusReplyId=60"
        XCTAssertEqual(share.link?.absoluteString, link)
        XCTAssertEqual(share.text, "Yes\n\n\(link)")
    }

    func testAnswerOfAnUnknownThreadHasNoLink() throws {
        var answer = AnswerMessage(id: 60)
        answer.content = "Yes"

        let share = try share(answer)

        XCTAssertNil(share.link)
        XCTAssertEqual(share.text, "Yes")
    }

    func testForwardWithoutACommentSharesOnlyItsLink() throws {
        for content in [nil, "", " \n"] {
            let share = try share(message(content))

            XCTAssertNil(share.text)
            XCTAssertNotNil(share.link)
        }
    }

    // MARK: Question

    func testSharingOutOfAPrivateConversationNeedsAQuestion() throws {
        var privateChannel = Channel.mock
        privateChannel.isPublic = false
        let conversations: [Conversation] = [
            .oneToOneChat(conversation: OneToOneChat(id: 1)),
            .groupChat(conversation: GroupChat(id: 1)),
            .channel(conversation: privateChannel),
            // A link opens a channel before anything but its id is known.
            .channel(conversation: Channel(id: 1))
        ]

        for conversation in conversations {
            XCTAssertTrue(try share(message("Hi"), in: conversation).needsQuestion)
        }
    }

    func testSharingOutOfAPublicChannelNeedsNoQuestion() throws {
        XCTAssertFalse(try share(message("Hi"), in: .channel(conversation: .mock)).needsQuestion)
    }

    // MARK: Conversation

    private func viewModel(of conversation: Conversation) throws -> ConversationViewModel {
        ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: conversation,
            messagesRepository: try MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            skipLoadingData: true)
    }

    func testConversationSharesItsNameAndLink() throws {
        let viewModel = try viewModel(of: .channel(conversation: .mock))
        let server = try XCTUnwrap(UserSessionFactory.shared.institution?.baseURL)

        let link = try XCTUnwrap(viewModel.webLink)

        XCTAssertEqual(link.title, "Announcements")
        XCTAssertEqual(link.url, ArtemisWebLinks(serverURL: server).conversation(id: 1, courseId: viewModel.course.id))
    }

    /// The name of a chat names its members, so it must not leave the app without the question.
    func testOnlyThePrivateConversationAsksBeforeItsLinkIsShared() throws {
        XCTAssertTrue(try viewModel(of: .oneToOneChat(conversation: OneToOneChat(id: 1))).asksBeforeSharingLink)
        XCTAssertTrue(try viewModel(of: .groupChat(conversation: GroupChat(id: 1))).asksBeforeSharingLink)
        XCTAssertFalse(try viewModel(of: .channel(conversation: .mock)).asksBeforeSharingLink)
    }
}
