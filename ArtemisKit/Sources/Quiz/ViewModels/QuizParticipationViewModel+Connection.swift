import APIClient

extension QuizParticipationViewModel {
    /// Messages that are sent while there is no connection are lost, so what they would have told is loaded after a reconnect.
    func refreshAfterReconnects() async {
        // The connection can be lost again while the server answers, so the states are read on meanwhile.
        await withDiscardingTaskGroup { group in
            var wasInterrupted = false
            for await state in connectionStates() {
                isConnected = state == .connected
                switch state {
                case .connected:
                    if wasInterrupted && isWaitingForMessage {
                        group.addTask { await self.startParticipation() }
                    }
                    wasInterrupted = false
                case .disconnected:
                    wasInterrupted = true
                case .connecting: break
                }
            }
        }
    }
}
