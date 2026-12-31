//
//  Message+KeepingUserValues.swift
//  ArtemisKit
//

import SharedModels

extension Message {
    /// Keeps the values of the shown message that an update from the websocket does not contain.
    ///
    /// The server sends the same update to all users of a conversation. It does not contain the bookmarks of this user,
    /// and it can lack `authorRole`. An answer that was not shown before has no bookmark.
    func keepingUserValues(of shown: Message?) -> Message {
        var updated = self
        updated.authorRole = authorRole ?? shown?.authorRole
        updated.isSaved = shown?.isSaved ?? false
        updated.answers = answers?.map { answer in
            let shownAnswer = shown?.answers?.first { $0.id == answer.id }
            var updatedAnswer = answer
            updatedAnswer.authorRole = answer.authorRole ?? shownAnswer?.authorRole
            updatedAnswer.isSaved = shownAnswer?.isSaved ?? false
            return updatedAnswer
        }
        return updated
    }
}
