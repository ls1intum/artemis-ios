import Foundation
import SharedModels
import XCTest
@testable import Messages

/// A topic stays subscribed while anyone holds it, and every topic delivers to the streams that belong to it.
@MainActor
final class SocketSubscriptionOwnerTests: XCTestCase {
    /// Records the stomp subscriptions that the handler opens and lets a test send on them.
    private final class FakeStomp: Sendable {
        private let opened = Locked<[String]>([])
        private let ended = Locked<[String]>([])
        private let endWatchers = Locked<[String: XCTestExpectation]>([:])
        private let continuations = Locked<[String: [AsyncStream<(any Sendable)?>.Continuation]]>([:])

        var openedTopics: [String] { opened.value }
        var endedTopics: [String] { ended.value }

        /// Is fulfilled whenever a subscription to the topic ends; inverted, it fails when one ends.
        func endOf(_ topic: String, inverted: Bool = false) -> XCTestExpectation {
            let expectation = XCTestExpectation(description: "\(topic) ended")
            expectation.isInverted = inverted
            endWatchers.value[topic] = expectation
            return expectation
        }

        func subscribe(to topic: String) -> AsyncStream<(any Sendable)?> {
            let (stream, continuation) = AsyncStream.makeStream(of: (any Sendable)?.self)
            continuation.onTermination = { [ended, endWatchers] _ in
                ended.value.append(topic)
                endWatchers.value[topic]?.fulfill()
            }
            opened.value.append(topic)
            continuations.value[topic, default: []].append(continuation)
            return stream
        }

        /// Sends on the latest subscription to the topic.
        func send(_ message: String, on topic: String) {
            continuations.value[topic]?.last?.yield(message)
        }
    }

    private let channelTopic = WebSocketTopic.makeChannelNotifications(courseId: 1)

    private func handler(_ stomp: FakeStomp) -> SocketConnectionHandler {
        SocketConnectionHandler(subscribe: stomp.subscribe(to:))
    }

    private func openCount(_ topic: String, in stomp: FakeStomp) -> Int {
        stomp.openedTopics.filter { $0 == topic }.count
    }

    private func endCount(_ topic: String, in stomp: FakeStomp) -> Int {
        stomp.endedTopics.filter { $0 == topic }.count
    }

    /// The first `count` elements of the stream, or what arrived before the timeout.
    private func elements<Element: Sendable>(_ count: Int, of stream: AsyncStream<Element>) async -> [Element] {
        let received = Locked<[Element]>([])
        let done = expectation(description: "\(count) elements")
        let reader = Task {
            for await element in stream.prefix(count) {
                received.value.append(element)
            }
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 5)
        reader.cancel()
        return received.value
    }

    private func encoded<Value: Encodable>(_ value: Value) throws -> String {
        try XCTUnwrap(String(data: JSONEncoder().encode(value), encoding: .utf8))
    }

    private func channel(_ id: Int64) -> Conversation {
        var channel = Channel(id: id)
        channel.isCourseWide = true
        return Conversation(conversation: channel)!
    }

    func testHoldersOfOneTopicShareOneSubscriptionUntilTheLastLeaves() async {
        let stomp = FakeStomp()
        let handler = handler(stomp)

        let list = handler.subscribeToChannelNotifications(courseId: 1)
        let conversation = handler.subscribeToChannelNotifications(courseId: 1)
        XCTAssertEqual(openCount(channelTopic, in: stomp), 1)

        // Leaving a conversation must not end the topic that the conversation list still holds.
        let stillOpen = stomp.endOf(channelTopic, inverted: true)
        conversation.cancel()
        await fulfillment(of: [stillOpen], timeout: 0.5)

        let ended = stomp.endOf(channelTopic)
        list.cancel()
        await fulfillment(of: [ended], timeout: 5)
        XCTAssertEqual(endCount(channelTopic, in: stomp), 1)
    }

    func testTopicIsSubscribedAgainAfterItWasReleased() async {
        let stomp = FakeStomp()
        let handler = handler(stomp)

        let ended = stomp.endOf(channelTopic)
        handler.subscribeToChannelNotifications(courseId: 1).cancel()
        let again = handler.subscribeToChannelNotifications(courseId: 1)
        await fulfillment(of: [ended], timeout: 5)

        XCTAssertEqual(openCount(channelTopic, in: stomp), 2)
        XCTAssertEqual(endCount(channelTopic, in: stomp), 1)
        withExtendedLifetime(again) {}
    }

    func testReplacementReceivesWhileTheReleasedSubscriptionEnds() async throws {
        let stomp = FakeStomp()
        let handler = handler(stomp)
        let messages = handler.messages()

        let ended = stomp.endOf(channelTopic)
        handler.subscribeToChannelNotifications(courseId: 1).cancel()
        let replacement = handler.subscribeToChannelNotifications(courseId: 1)
        await fulfillment(of: [ended], timeout: 5)
        stomp.send(try encoded(MessageWebsocketDTO(post: Message(id: 5), action: .create, notification: nil)), on: channelTopic)

        let received = await elements(1, of: messages)
        XCTAssertEqual(received.map(\.post.id), [5])
        withExtendedLifetime(replacement) {}
    }

    func testCoursesHaveSubscriptionsOfTheirOwn() {
        let stomp = FakeStomp()
        let handler = handler(stomp)

        let first = handler.subscribeToChannelNotifications(courseId: 1)
        let second = handler.subscribeToChannelNotifications(courseId: 2)

        XCTAssertEqual(stomp.openedTopics, [channelTopic, WebSocketTopic.makeChannelNotifications(courseId: 2)])
        withExtendedLifetime((first, second)) {}
    }

    func testReleasingTheTokenEndsItsHold() async {
        let stomp = FakeStomp()
        let handler = handler(stomp)

        let topic = WebSocketTopic.makeConversationNotifications(userId: 3)
        let ended = stomp.endOf(topic)
        var token: SocketSubscription? = handler.subscribeToConversationNotifications(userId: 3)
        withExtendedLifetime(token) {}
        token = nil

        await fulfillment(of: [ended], timeout: 5)
        XCTAssertEqual(endCount(topic, in: stomp), 1)
    }

    func testCancellingTwiceReleasesOnce() async {
        let stomp = FakeStomp()
        let handler = handler(stomp)

        var first: SocketSubscription? = handler.subscribeToChannelNotifications(courseId: 1)
        let second = handler.subscribeToChannelNotifications(courseId: 1)
        let stillOpen = stomp.endOf(channelTopic, inverted: true)
        first?.cancel()
        first?.cancel()
        first = nil

        await fulfillment(of: [stillOpen], timeout: 0.5)
        withExtendedLifetime(second) {}
    }

    func testTokenDoesNotKeepTheHandlerAlive() async {
        let stomp = FakeStomp()
        var handler: SocketConnectionHandler? = handler(stomp)
        weak let weakHandler = handler
        let token = handler?.subscribeToChannelNotifications(courseId: 1)
        let ended = stomp.endOf(channelTopic)

        handler = nil

        XCTAssertNil(weakHandler)
        // A handler that goes away ends the subscriptions it opened.
        await fulfillment(of: [ended], timeout: 5)
        token?.cancel()
    }

    func testMessageReachesEveryListenerOnceAlthoughTwoHoldTheTopic() async throws {
        let stomp = FakeStomp()
        let handler = handler(stomp)
        let messages = handler.messages()
        let first = handler.subscribeToChannelNotifications(courseId: 1)
        let second = handler.subscribeToChannelNotifications(courseId: 1)

        stomp.send(try encoded(MessageWebsocketDTO(post: Message(id: 1), action: .create, notification: nil)), on: channelTopic)
        stomp.send(try encoded(MessageWebsocketDTO(post: Message(id: 2), action: .create, notification: nil)), on: channelTopic)

        let received = await elements(2, of: messages)
        XCTAssertEqual(received.map(\.post.id), [1, 2])
        withExtendedLifetime((first, second)) {}
    }

    func testMembershipEventsReachOnlyTheirCourse() async throws {
        let stomp = FakeStomp()
        let handler = handler(stomp)
        let firstCourse = handler.conversations(courseId: 1)
        let secondCourse = handler.conversations(courseId: 2)
        let first = handler.subscribeToMembershipNotifications(courseId: 1, userId: 3)
        let second = handler.subscribeToMembershipNotifications(courseId: 2, userId: 3)

        stomp.send(try encoded(ConversationWebsocketDTO(conversation: channel(10), action: .create)),
                   on: WebSocketTopic.makeConversationMembershipNotifications(courseId: 1, userId: 3))
        stomp.send(try encoded(ConversationWebsocketDTO(conversation: channel(20), action: .create)),
                   on: WebSocketTopic.makeConversationMembershipNotifications(courseId: 2, userId: 3))

        let firstReceived = await elements(1, of: firstCourse)
        let secondReceived = await elements(1, of: secondCourse)
        XCTAssertEqual(firstReceived.map(\.conversation.id), [10])
        XCTAssertEqual(secondReceived.map(\.conversation.id), [20])
        withExtendedLifetime((first, second)) {}
    }

    func testReadEventsReachTheReadStream() async {
        let stomp = FakeStomp()
        let handler = handler(stomp)
        let reads = handler.conversationsRead()
        let subscription = handler.subscribeToReadNotifications(courseId: 1, userId: 3)

        stomp.send(#"{"conversationIds":[10,11]}"#, on: WebSocketTopic.makeConversationReadNotifications(courseId: 1, userId: 3))

        let received = await elements(1, of: reads)
        XCTAssertEqual(received.map(\.conversationIds), [[10, 11]])
        withExtendedLifetime(subscription) {}
    }
}
