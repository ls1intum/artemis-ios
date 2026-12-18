import SharedModels

extension Conversation {
    /// Whether the signed-in user may post in this conversation. The server rejects new messages in an archived channel,
    /// and in an announcement channel from everyone without moderation rights.
    var isAllowedToPost: Bool {
        guard let channel = baseConversation as? Channel else {
            return true
        }
        if channel.isArchived ?? false {
            return false
        }
        if channel.isAnnouncementChannel ?? false && !(channel.hasChannelModerationRights ?? false) {
            return false
        }
        return true
    }
}
