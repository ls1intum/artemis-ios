//
//  QueuedMessageUploading.swift
//  ArtemisKit
//

import Foundation

/// Identifies an upload across launches: the message, the attempt and the login session it was created for.
struct QueuedMessageUploadTag: Codable, Hashable, Sendable {
    let clientID: UUID
    let attemptID: UUID
    let sessionID: UUID
}

/// Uploads queued messages so that they are sent while the app is suspended. A protocol, so that tests see the uploads
/// instead of a background `URLSession`.
@MainActor
protocol QueuedMessageUploading: AnyObject {
    /// Receives every finished upload, also the ones of an earlier launch.
    var onCompletion: (@MainActor (QueuedMessageUploadTag, QueuedMessageUploadOutcome) async -> Void)? { get set }
    /// Called once the system delivered the events of the uploads that finished while the app was not running.
    var onEventsDelivered: (@MainActor () -> Void)? { get set }

    /// Whether the end of the upload `attemptID` was reported in this launch, also while it is still being handled.
    func hasReceivedCompletion(of attemptID: UUID) -> Bool
    /// The uploads that have not finished yet, also those of an earlier launch.
    func pendingUploads() async -> [QueuedMessageUploadTag]
    /// Starts an upload of `body`, not before `earliestBeginDate`.
    func upload(_ request: URLRequest, body: Data, tag: QueuedMessageUploadTag, earliestBeginDate: Date?) throws
    /// Cancels the uploads of a login session that ended.
    func cancelUploads(ofSession sessionID: UUID)
}
