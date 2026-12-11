//
//  VisibleCommunication.swift
//  ArtemisKit
//

/// A conversation or a thread that the user can see right now.
public enum VisibleCommunication: Hashable {
    case conversation(id: Int64)
    /// `postId` is the root post of the thread.
    case thread(conversationId: Int64, postId: Int64)
}
