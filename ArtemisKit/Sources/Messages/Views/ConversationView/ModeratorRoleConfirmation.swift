//
//  ModeratorRoleConfirmation.swift
//  ArtemisKit
//

import RswiftResources
import SharedModels
import SwiftUI

/// Asks before a member becomes a moderator of a channel or loses the role, because the role gives rights over the channel
/// and its members, and a swipe is easily made by accident.
struct ModeratorRoleConfirmation: ViewModifier {
    struct Change: Identifiable {
        let member: ConversationUser
        let isModerator: Bool

        var id: Int64 {
            member.id
        }
    }

    @Binding var change: Change?
    let confirm: (Change) -> Void

    func body(content: Content) -> some View {
        content.alert(title, isPresented: isPresented, presenting: change) { change in
            Button(change.isModerator
                   ? R.string.localizable.makeModeratorButtonLabel()
                   : R.string.localizable.revokeModeratorButtonLabel()) {
                confirm(change)
            }
            Button(R.string.localizable.cancel(), role: .cancel) {}
        } message: { change in
            Text(change.isModerator
                 ? R.string.localizable.makeModeratorMessage()
                 : R.string.localizable.revokeModeratorMessage())
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { change != nil }, set: { isPresented in
            if !isPresented {
                change = nil
            }
        })
    }

    private var title: String {
        guard let change else {
            return ""
        }
        let name = change.member.name ?? change.member.login ?? ""
        return change.isModerator
            ? R.string.localizable.makeModeratorTitle(name)
            : R.string.localizable.revokeModeratorTitle(name)
    }
}

extension View {
    func moderatorRoleConfirmation(change: Binding<ModeratorRoleConfirmation.Change?>,
                                   confirm: @escaping (ModeratorRoleConfirmation.Change) -> Void) -> some View {
        modifier(ModeratorRoleConfirmation(change: change, confirm: confirm))
    }
}
