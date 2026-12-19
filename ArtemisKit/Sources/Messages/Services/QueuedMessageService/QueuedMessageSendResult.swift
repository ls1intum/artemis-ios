//
//  QueuedMessageSendResult.swift
//  ArtemisKit
//

import Foundation

/// What became of one upload of a queued message.
enum QueuedMessageSendResult: Equatable, Sendable {
    /// The server created the message.
    case sent
    /// The server did not create the message. The attempt counts; `isFinal` if trying again cannot help.
    case notSent(statusCode: Int?, isFinal: Bool)
    /// The server may have created the message, so it must not be sent again without the user (NET-9).
    case uncertain
    /// The request never left the device, for example while offline. The attempt does not count.
    case notTransmitted
    /// The server rejected the credentials of the session.
    case unauthorized

    /// Maps the end of an upload. A message counts as sent only if the server answered the request itself, without a
    /// redirect, with success and the created post; a redirect turns the POST into another request.
    init(_ outcome: QueuedMessageUploadOutcome) {
        if let error = outcome.error {
            self = Self.result(of: error, bytesSent: outcome.bytesSent)
            return
        }
        guard !outcome.wasRedirected, let statusCode = outcome.statusCode else {
            self = .uncertain
            return
        }
        switch statusCode {
        case 200..<300:
            // A body that is not the created post leaves open whether the server created it.
            self = (try? JSONDecoder().decode(CreatedPost.self, from: outcome.body)) != nil ? .sent : .uncertain
        case 401:
            self = .unauthorized
        case 408, 429, 500..<600:
            self = .notSent(statusCode: statusCode, isFinal: false)
        case 400..<500:
            self = .notSent(statusCode: statusCode, isFinal: true)
        default:
            self = .uncertain
        }
    }

    private static func result(of error: URLError, bytesSent: Int64) -> Self {
        guard bytesSent == 0 else {
            return .uncertain
        }
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .networkConnectionLost, .cancelled:
            return .notTransmitted
        default:
            return .notSent(statusCode: nil, isFinal: false)
        }
    }

    /// The part of the created post that proves that the server created it.
    private struct CreatedPost: Decodable {
        let id: Int64
    }
}

/// How an upload ended, as the URL loading system reports it.
struct QueuedMessageUploadOutcome: Sendable {
    let statusCode: Int?
    let body: Data
    let error: URLError?
    let bytesSent: Int64
    let wasRedirected: Bool
}
