import Common
import XCTest
@testable import Messages

/// A message shows a preview card for each of its web links, up to five, unless the author removed the preview.
@MainActor
final class MessageLinkPreviewTests: XCTestCase {
    private struct LinkPreviewServiceFake: LinkPreviewService {
        let answer: @Sendable (URL) async -> DataState<LinkPreview>

        func linkPreview(for url: URL) async -> DataState<LinkPreview> {
            await answer(url)
        }
    }

    private func preview(_ title: String, url: String) -> LinkPreview {
        LinkPreview(title: title, description: "About \(title)", image: nil, url: url)
    }

    private func urls(_ text: String) -> [String] {
        MessageLinks.previewableURLs(in: text).map(\.absoluteString)
    }

    // MARK: Links of a message

    func testFindsTheLinksInTheOrderTheyAppear() {
        XCTAssertEqual(urls("see https://example.com/a and http://example.org/b?x=1 now"),
                       ["https://example.com/a", "http://example.org/b?x=1"])
    }

    func testRepeatedLinkHasOneCard() {
        XCTAssertEqual(urls("https://example.com/a https://example.com/a"), ["https://example.com/a"])
    }

    func testPunctuationAfterALinkIsNotPartOfIt() {
        XCTAssertEqual(urls("Have a look at https://example.com/a, or https://example.com/b."),
                       ["https://example.com/a", "https://example.com/b"])
    }

    func testLinkOfMarkdownEndsBeforeTheBracket() {
        XCTAssertEqual(urls("[the docs](https://example.com/docs) are good"), ["https://example.com/docs"])
    }

    func testLinkKeepsTheParenthesesThatAreOpenedInIt() {
        XCTAssertEqual(urls("[Foo](https://en.wikipedia.org/wiki/Foo_(bar)) (or https://example.com/a)"),
                       ["https://en.wikipedia.org/wiki/Foo_(bar)", "https://example.com/a"])
    }

    func testLinkInPointyBracketsWasRemovedFromThePreviews() {
        XCTAssertEqual(urls("<https://example.com/a> and https://example.com/b"), ["https://example.com/b"])
    }

    func testAtMostFiveLinksGetACard() {
        let text = (1...8).map { "https://example.com/\($0)" }.joined(separator: " ")
        XCTAssertEqual(urls(text), (1...5).map { "https://example.com/\($0)" })
    }

    func testMessageWithoutLinksHasNone() {
        XCTAssertEqual(urls("nothing to see, not even example.com or ftp://example.com"), [])
    }

    // MARK: Cards

    func testCardsFollowTheOrderOfTheLinks() async {
        let model = MessageLinkPreviewsViewModel(service: LinkPreviewServiceFake(answer: { url in
            // The first link answers last.
            if url.absoluteString.hasSuffix("/1") {
                await Task.yield()
            }
            return .done(response: LinkPreview(title: url.lastPathComponent, description: nil, image: nil,
                                               url: url.absoluteString))
        }))

        await model.load(content: "https://example.com/1 https://example.com/2")

        XCTAssertEqual(model.cards.map(\.preview.title), ["1", "2"])
    }

    func testLinkWithoutAUsablePreviewHasNoCard() async {
        let model = MessageLinkPreviewsViewModel(service: LinkPreviewServiceFake(answer: { url in
            switch url.lastPathComponent {
            case "empty":
                return .done(response: LinkPreview(title: "", description: nil, image: nil, url: url.absoluteString))
            case "failing":
                return .failure(error: UserFacingError(title: "Offline"))
            default:
                return .done(response: LinkPreview(title: "Good", description: nil, image: nil, url: url.absoluteString))
            }
        }))

        await model.load(content: "https://example.com/empty https://example.com/failing https://example.com/good")

        XCTAssertEqual(model.cards.map(\.preview.title), ["Good"])
    }

    func testMessageWithoutLinksAsksNothing() async {
        let model = MessageLinkPreviewsViewModel(service: LinkPreviewServiceFake(answer: { _ in
            XCTFail("The server must not be asked")
            return .loading
        }))

        await model.load(content: "no link here")

        XCTAssertEqual(model.cards, [])
    }

    func testCardsOfAnOutdatedMessageAreNotShown() async {
        let model = MessageLinkPreviewsViewModel(service: LinkPreviewServiceFake(answer: { url in
            .done(response: LinkPreview(title: "Old", description: nil, image: nil, url: url.absoluteString))
        }))

        let task = Task { await model.load(content: "https://example.com/old") }
        task.cancel()
        await task.value

        XCTAssertEqual(model.cards, [])
    }

    func testPreviewWithoutTitleIsNotShowable() {
        XCTAssertFalse(LinkPreview(title: nil, description: "d", image: nil, url: "https://example.com").isShowable)
        XCTAssertFalse(LinkPreview(title: "", description: "d", image: nil, url: "https://example.com").isShowable)
        XCTAssertTrue(preview("t", url: "https://example.com").isShowable)
    }

    func testCardOpensTheLinkOfTheMessageNotTheAddressTheServerAnswered() async {
        let model = MessageLinkPreviewsViewModel(service: LinkPreviewServiceFake(answer: { _ in
            .done(response: LinkPreview(title: "Page", description: nil, image: nil, url: "myapp://delete-account"))
        }))

        await model.load(content: "see https://example.com/page")

        XCTAssertEqual(model.cards.map(\.link.absoluteString), ["https://example.com/page"])
    }

    func testOnlySecureImagesAreLoaded() {
        func imageURL(_ image: String?) -> String? {
            LinkPreview(title: "t", description: nil, image: image, url: nil).imageURL?.absoluteString
        }
        XCTAssertEqual(imageURL("https://example.com/i.png"), "https://example.com/i.png")
        XCTAssertNil(imageURL("http://example.com/i.png"))
        XCTAssertNil(imageURL("file:///etc/hosts"))
        XCTAssertNil(imageURL(""))
        XCTAssertNil(imageURL(nil))
    }

    func testPreviewDecodesTheAnswerOfTheServer() throws {
        let json = #"{"title": "Artemis", "description": "A platform", "image": "https://example.com/i.png", "url": "https://example.com"}"#
        let decoded = try JSONDecoder().decode(LinkPreview.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.title, "Artemis")
        XCTAssertEqual(decoded.imageURL?.absoluteString, "https://example.com/i.png")
        XCTAssertEqual(decoded.url, "https://example.com")
    }
}
