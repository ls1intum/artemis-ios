import Common
import Foundation
import SwiftyBeaver

/// The drafts and queued messages that the communication module stores for a login session.
public enum MessagesSessionData {
    /// Removes the drafts and queued messages of the login session `sessionID`, which ended, and stops their uploads,
    /// so the next account never sees or sends them.
    @MainActor
    public static func removeData(ofEndedSession sessionID: UUID) {
        QueuedMessageServiceFactory.shared.sessionEnded(sessionID)
        removeData(ofEndedSession: sessionID, from: .shared)
    }

    @MainActor
    static func removeData(ofEndedSession sessionID: UUID, from repository: MessagesRepository) {
        do {
            try repository.removeData(ofEndedSession: sessionID)
        } catch {
            // The data still belongs to the ended session, so the next access of another session removes it first.
            log.error(error)
        }
    }
}
