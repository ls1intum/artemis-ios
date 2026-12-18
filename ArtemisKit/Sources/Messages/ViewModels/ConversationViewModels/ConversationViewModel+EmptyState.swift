import Foundation

extension ConversationViewModel {
    /// What an empty conversation says below its title. It invites to write the first message only where the user may
    /// post, which excludes students in announcement channels and everyone in archived channels.
    var emptyStateDescription: String? {
        guard filter.selectedFilter == "all" else {
            return String(localized: .noMatchingMessages)
        }
        return isAllowedToPost ? String(localized: .noMessagesDescription) : nil
    }
}
