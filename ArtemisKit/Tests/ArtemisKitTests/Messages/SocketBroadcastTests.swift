import XCTest
@testable import Messages

final class SocketBroadcastTests: XCTestCase {
    func testEveryStreamReceivesEveryElementInOrder() async {
        let broadcast = SocketBroadcast<Int>()
        let first = broadcast.stream()
        let second = broadcast.stream()

        broadcast.send(1)
        broadcast.send(2)

        var firstReceived: [Int] = []
        for await element in first.prefix(2) { firstReceived.append(element) }
        var secondReceived: [Int] = []
        for await element in second.prefix(2) { secondReceived.append(element) }

        XCTAssertEqual(firstReceived, [1, 2])
        XCTAssertEqual(secondReceived, [1, 2])
    }

    func testStreamDoesNotReceiveWhatWasSentBeforeItWasRequested() async {
        let broadcast = SocketBroadcast<Int>()
        broadcast.send(1)
        let late = broadcast.stream()

        broadcast.send(2)

        var received: [Int] = []
        for await element in late.prefix(1) { received.append(element) }
        XCTAssertEqual(received, [2])
    }

    func testCancellingTheReadingTaskReleasesItsStream() async {
        let broadcast = SocketBroadcast<Int>()
        let stream = broadcast.stream()
        XCTAssertEqual(broadcast.subscriberCount, 1)

        let task = Task { for await _ in stream {} }
        task.cancel()
        await task.value

        XCTAssertEqual(broadcast.subscriberCount, 0)
    }
}
