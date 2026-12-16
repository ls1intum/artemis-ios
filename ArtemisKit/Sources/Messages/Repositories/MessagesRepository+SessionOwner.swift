//
//  MessagesRepository+SessionOwner.swift
//  ArtemisKit
//

import Common
import Foundation
import UserStore

extension MessagesRepository {

    /// Remembers the login session that the stored drafts and queued messages belong to.
    struct SessionOwner {
        private static let key = "MessagesRepositoryOwnerSession"

        /// The current login session, or `nil` while logged out.
        let currentSessionID: @MainActor () -> UUID?
        let store: UserDefaults

        @MainActor static let live = SessionOwner(currentSessionID: { UserSessionFactory.shared.sessionID }, store: .standard)

        var sessionID: UUID? {
            store.string(forKey: Self.key).flatMap(UUID.init(uuidString:))
        }

        func setSessionID(_ sessionID: UUID?) {
            if let sessionID {
                store.set(sessionID.uuidString, forKey: Self.key)
            } else {
                store.removeObject(forKey: Self.key)
            }
        }
    }
}
