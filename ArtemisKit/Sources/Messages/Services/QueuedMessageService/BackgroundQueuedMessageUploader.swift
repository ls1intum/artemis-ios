//
//  BackgroundQueuedMessageUploader.swift
//  ArtemisKit
//

import Common
import Foundation
import SwiftyBeaver

/// Uploads queued messages with a background `URLSession`, which the system keeps sending while the app is suspended
/// and which waits for a connection by itself. This is the one place besides `APIClient` that sends to the server
/// (NET-1 exception, see the pull request): `APIClient` cannot hand a request to the system.
///
/// The session stores and accepts no cookies. Every upload carries the token of the login session it was created for,
/// so a later login never lends its credentials to it. A background session follows redirects without asking its
/// delegate, so unlike `APIClient` it cannot drop the token on a redirect to another origin (NET-8 exception, see the
/// pull request): the token only goes to a fixed API path of the signed-in server, which never redirects it.
@MainActor
final class BackgroundQueuedMessageUploader: QueuedMessageUploading {
    var onCompletion: (@MainActor (QueuedMessageUploadTag, QueuedMessageUploadOutcome) async -> Void)? {
        didSet {
            guard onCompletion != nil else {
                return
            }
            waitingForRecipient.forEach { $0.resume() }
            waitingForRecipient.removeAll()
        }
    }
    var onEventsDelivered: (@MainActor () -> Void)?

    /// Uploads of an earlier launch that finished before the sender took over; they wait for it, and the system's
    /// handler waits for them.
    private var waitingForRecipient: [CheckedContinuation<Void, Never>] = []

    private let identifier: String
    private let delegate = QueuedMessageUploadDelegate()
    /// Created once the delegate knows where to hand the events, which the session may deliver at once.
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }()

    init(identifier: String) {
        self.identifier = identifier
        delegate.setRecipient(
            completion: { [weak self] tag, outcome in
                await self?.deliver(tag: tag, outcome: outcome)
            },
            eventsDelivered: { [weak self] in
                await self?.onEventsDelivered?()
            })
        // Reconnects the session of an earlier launch, so its finished uploads are reported.
        _ = session
    }

    private func deliver(tag: QueuedMessageUploadTag, outcome: QueuedMessageUploadOutcome) async {
        if onCompletion == nil {
            await withCheckedContinuation { waitingForRecipient.append($0) }
        }
        await onCompletion?(tag, outcome)
    }

    /// Keeps the handler that the system passed with the events of this session and calls it once they were handled.
    func handleEvents(completionHandler: @escaping @MainActor @Sendable () -> Void) {
        delegate.setSystemCompletionHandler(completionHandler)
    }

    func hasReceivedCompletion(of attemptID: UUID) -> Bool {
        delegate.hasReceived(attemptID: attemptID)
    }

    func pendingUploads() async -> [QueuedMessageUploadTag] {
        await session.allTasks
            .filter { $0.state != .completed }
            .compactMap { QueuedMessageUploadDelegate.tag(of: $0) }
    }

    func upload(_ request: URLRequest, body: Data, tag: QueuedMessageUploadTag, earliestBeginDate: Date?) throws {
        let file = try QueuedMessageUploadDelegate.bodyFile(of: tag)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Readable while the device is locked, because the system also starts uploads then.
        try body.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let task = session.uploadTask(with: request, fromFile: file)
        task.taskDescription = try String(bytes: JSONEncoder().encode(tag), encoding: .utf8)
        task.earliestBeginDate = earliestBeginDate
        task.resume()
    }

    func cancelUploads(ofSession sessionID: UUID) {
        Task {
            for task in await session.allTasks where QueuedMessageUploadDelegate.tag(of: task)?.sessionID == sessionID {
                task.cancel()
            }
        }
    }
}
