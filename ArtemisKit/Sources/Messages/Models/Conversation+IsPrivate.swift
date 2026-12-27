import SharedModels

extension Conversation {
    /// Whether only its members can see the conversation. A channel that is not loaded yet counts as private.
    var isPrivate: Bool {
        (baseConversation as? Channel)?.isPublic != true
    }
}
