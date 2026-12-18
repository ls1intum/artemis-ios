import SharedModels

extension ConversationViewModel {
    /// Applies the changes of this conversation that arrive on `changes` until the stream ends.
    func listen(toMembershipChanges changes: AsyncStream<ConversationWebsocketDTO>) {
        membershipTask?.cancel()
        membershipTask = Task { [weak self] in
            for await change in changes {
                guard let self else {
                    return
                }
                apply(change)
            }
        }
    }

    /// The server sends an update when the conversation changes, for example when it is archived, and a deletion when
    /// the user no longer belongs to it.
    private func apply(_ change: ConversationWebsocketDTO) {
        guard change.conversation.id == conversation.id else {
            return
        }
        switch change.action {
        case .update:
            conversation = change.conversation
            membershipRevision += 1
        case .delete:
            isMembershipEnded = true
        case .create, .newMessage:
            break
        }
    }
}
