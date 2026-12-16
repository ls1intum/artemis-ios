import Foundation

/// The identity of the actions menu of a message, so that a scroll view can bring the menu into view.
struct MessageActionsScrollTarget: Hashable {
    let messageId: Int64
}
