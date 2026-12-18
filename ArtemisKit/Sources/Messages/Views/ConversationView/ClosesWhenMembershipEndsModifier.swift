import Navigation
import SwiftUI

/// Closes the conversation, and what was opened from it, once the user no longer belongs to it, as the web client does.
/// Threads opened from a notification or a link have a model of their own, so they close by themselves.
struct ClosesWhenMembershipEndsModifier: ViewModifier {
    @Environment(NavigationController.self) private var navigationController
    let viewModel: ConversationViewModel

    func body(content: Content) -> some View {
        content
            .onChange(of: viewModel.isMembershipEnded, initial: true) { _, hasEnded in
                if hasEnded {
                    navigationController.closeConversation()
                }
            }
    }
}

extension View {
    func closesWhenMembershipEnds(of viewModel: ConversationViewModel) -> some View {
        modifier(ClosesWhenMembershipEndsModifier(viewModel: viewModel))
    }
}
