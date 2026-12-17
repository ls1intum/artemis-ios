import Foundation

/// The hold of one view model on a websocket topic. It ends with `cancel()` or when the subscription goes away.
@MainActor
final class SocketSubscription {
    private weak var handler: SocketConnectionHandler?
    private let topic: String
    private var isCancelled = false

    init(handler: SocketConnectionHandler, topic: String) {
        self.handler = handler
        self.topic = topic
    }

    isolated deinit {
        cancel()
    }

    func cancel() {
        guard !isCancelled else {
            return
        }
        isCancelled = true
        handler?.release(topic)
    }
}
