//
//  SendMessageViewModelDelegate.swift
//
//
//  Created by Nityananda Zbil on 28.02.24.
//

import Common
import SharedModels
import SwiftUI

@MainActor
struct SendMessageViewModelDelegate {
    var didEditMessage: ((BaseMessage) -> Void)?
    let presentError: (UserFacingError) -> Void
    /// Returns true once the message has been accepted by the persistent queue or server.
    let sendMessage: (String) async -> Bool
    /// Queues a reply to the post and returns true once the queue accepted it. A composer that cannot reply refuses.
    let queueAnswer: (String, Message) async -> Bool

    init(presentError: @escaping (UserFacingError) -> Void,
         sendMessageWithResult: @escaping (String) async -> Bool,
         queueAnswer: @escaping (String, Message) async -> Bool = { _, _ in false }) {
        self.presentError = presentError
        self.sendMessage = sendMessageWithResult
        self.queueAnswer = queueAnswer
    }

    init(presentError: @escaping (UserFacingError) -> Void, sendMessage: @escaping (String) async -> Void) {
        self.init(presentError: presentError, sendMessageWithResult: { text in
            await sendMessage(text)
            return true
        })
    }
}
