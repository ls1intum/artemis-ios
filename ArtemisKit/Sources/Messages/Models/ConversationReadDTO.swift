//
//  ConversationReadDTO.swift
//  ArtemisKit
//

/// The conversations that the user read, on any device, either one by opening it or all of a course at once.
struct ConversationReadDTO: Codable {
    let conversationIds: [Int64]
}
