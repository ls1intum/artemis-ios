/// Holds a stubbed request until the test opens it, so a test can act
/// while the request is in flight.
@MainActor
final class Gate {
    private let reached: AsyncStream<Void>
    private let signalReached: AsyncStream<Void>.Continuation
    private let opened: AsyncStream<Void>
    private let signalOpened: AsyncStream<Void>.Continuation

    init(holding hook: ReferenceWritableKeyPath<IrisChatHttpServiceStub, (() async -> Void)?>, of service: IrisChatHttpServiceStub) {
        (reached, signalReached) = AsyncStream<Void>.makeStream()
        (opened, signalOpened) = AsyncStream<Void>.makeStream()
        service[keyPath: hook] = { [signalReached, opened] in
            signalReached.yield()
            for await _ in opened { break }
        }
    }

    func waitUntilReached() async {
        for await _ in reached { break }
    }

    func open() {
        signalOpened.yield()
    }
}
