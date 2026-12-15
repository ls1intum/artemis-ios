//
//  MessagesRepository+NotificationReplies.swift
//  ArtemisKit
//

import Foundation

/// A reply from a notification that was kept as a draft because it may not have been sent.
struct AppendedSegment: Equatable {
    let key: MessagesRepository.DraftKey
    let revision: UUID?
    let before: String
    let after: String
}

extension MessagesRepository {

    /// Adds a reply that may not have been sent to the answer draft of its thread, after any draft text already
    /// there. Reading and writing happen without a suspension point, so concurrent replies are both kept.
    func appendAnswerDraft(_ text: String, for key: DraftKey) throws -> AppendedSegment? {
        guard let messageId = key.messageId else {
            return nil
        }
        let before = try currentDraft(for: key)
        let after = before.isEmpty ? text : before + "\n\n" + text
        try insertMessage(host: key.host,
                          courseId: key.courseId,
                          conversationId: key.conversationId,
                          messageId: messageId,
                          answerMessageDraft: after)
        return AppendedSegment(key: key, revision: draftRevision(for: key), before: before, after: after)
    }

    /// Removes a reply kept by `appendAnswerDraft` once it turned out to be sent after all. Only if the draft is
    /// still exactly as the append left it; any later change, even retyping the same text, keeps the draft.
    @discardableResult
    func removeAppendedSegment(_ segment: AppendedSegment) throws -> Bool {
        guard let messageId = segment.key.messageId,
              draftRevision(for: segment.key) == segment.revision,
              try currentDraft(for: segment.key) == segment.after else {
            return false
        }
        try insertMessage(host: segment.key.host,
                          courseId: segment.key.courseId,
                          conversationId: segment.key.conversationId,
                          messageId: messageId,
                          answerMessageDraft: segment.before)
        return true
    }
}
