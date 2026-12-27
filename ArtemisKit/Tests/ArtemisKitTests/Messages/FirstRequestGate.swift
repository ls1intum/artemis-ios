/// Holds the first request until the test releases it, and answers every later request at once with a prepared value,
/// so that a test can let a newer request finish before an older one.
actor FirstRequestGate<Value: Sendable> {
    private var isFirstRequest = true
    private var hasHeldRequest = false
    private var held: CheckedContinuation<Value, Never>?
    private var requestWaiter: CheckedContinuation<Void, Never>?
    private var next: Value

    init(next: Value) {
        self.next = next
    }

    func answer() async -> Value {
        guard isFirstRequest else {
            return next
        }
        isFirstRequest = false
        return await withCheckedContinuation { continuation in
            held = continuation
            hasHeldRequest = true
            requestWaiter?.resume()
            requestWaiter = nil
        }
    }

    /// Returns once the first request is held.
    func waitForRequest() async {
        guard !hasHeldRequest else {
            return
        }
        await withCheckedContinuation { requestWaiter = $0 }
    }

    func answerNext(with value: Value) {
        next = value
    }

    func release(with value: Value) {
        held?.resume(returning: value)
        held = nil
    }
}
