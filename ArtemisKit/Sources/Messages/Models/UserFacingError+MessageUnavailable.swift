//
//  UserFacingError+MessageUnavailable.swift
//  ArtemisKit
//

import Common
import RswiftResources

extension UserFacingError {
    static let messageUnavailableCode = "messageUnavailable"

    /// The message does not exist (anymore), for example because its author deleted it. Retrying cannot help.
    static var messageUnavailable: UserFacingError {
        var error = UserFacingError(title: R.string.localizable.messageUnavailableTitle())
        error.code = messageUnavailableCode
        return error
    }

    var isMessageUnavailable: Bool {
        code == Self.messageUnavailableCode
    }
}

extension DataState {
    var isMessageUnavailable: Bool {
        if case .failure(let error) = self {
            return error.isMessageUnavailable
        }
        return false
    }

    /// Whether a reload that finished now may replace this state. A message that became unavailable while the
    /// reload was running stays unavailable, so a late response cannot bring back a deleted message.
    var acceptsReloadResult: Bool {
        !isMessageUnavailable
    }
}
