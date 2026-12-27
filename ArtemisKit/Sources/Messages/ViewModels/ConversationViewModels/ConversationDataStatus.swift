//
//  ConversationDataStatus.swift
//  ArtemisKit
//

/// Whether the loaded messages are known to match the server after the websocket reconnected.
enum ConversationDataStatus {
    /// The loaded messages are current, or no reload after a reconnect has failed.
    case upToDate
    /// The reload after a reconnect failed, so changes made while the websocket was down may be missing.
    case outdated
    /// The user asked to retry the failed reload, and it is running.
    case updating
}
