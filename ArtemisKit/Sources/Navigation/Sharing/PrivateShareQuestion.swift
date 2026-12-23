import SwiftUI

/// Whether the user is asked before `Item` leaves a private conversation. It keeps the item after the dialog is
/// closed, because the share sheet opens only then.
public struct PrivateShareQuestion<Item> {
    private(set) var item: Item?
    var isPresented = false

    public init() {}

    public mutating func ask(for item: Item) {
        self.item = item
        isPresented = true
    }
}

public extension View {
    /// Asks before something is shared out of a conversation that only its members can see. It belongs outside of a
    /// menu, which is gone when the question appears.
    /// - Parameter shareLink: The `ShareLink` for the item, which is the "yes" of the question and opens the share sheet.
    func privateShareQuestion<Item, Link: View>(
        _ question: Binding<PrivateShareQuestion<Item>>,
        @ViewBuilder shareLink: @escaping (Item) -> Link
    ) -> some View {
        confirmationDialog(String(localized: .privateShareQuestionTitle),
                           isPresented: question.isPresented,
                           titleVisibility: .visible,
                           presenting: question.wrappedValue.item) { item in
            shareLink(item)
            Button(.cancel, role: .cancel) {}
        } message: { _ in
            Text(.privateShareQuestionMessage)
        }
    }
}
