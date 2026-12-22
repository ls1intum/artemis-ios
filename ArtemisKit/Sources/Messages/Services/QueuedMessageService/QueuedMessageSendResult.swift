//
//  QueuedMessageSendResult.swift
//  ArtemisKit
//

import APIClient
import Common
import Foundation

/// What became of one attempt to send a queued message.
enum QueuedMessageSendResult: Equatable, Sendable {
    /// The server created the message.
    case sent
    /// The server did not create the message. The attempt counts; `isFinal` if trying again cannot help.
    case notSent(isFinal: Bool)
    /// The server may have created the message, so it must not be sent again without the user (NET-9).
    case uncertain
    /// The request never left the device, for example while offline. The attempt does not count.
    case notTransmitted
    /// The server rejected the credentials of the session.
    case unauthorized

    init(_ error: APIClientError) {
        switch error {
        case let .networkError(error):
            self = Self.result(of: (error as? URLError)?.code)
        case let .httpURLResponseError(statusCode, _):
            self = Self.result(ofStatusCode: statusCode?.rawValue)
        case let .jhipsterError(error):
            self = Self.result(ofStatusCode: error.status)
        case .sessionEnded:
            self = .notTransmitted
        case .decodingError, .notHTTPResponse:
            // The server answered with something else than the created message.
            self = .uncertain
        case .encodingError, .imageCompressionFailed, .invalidURL, .wrongParameters, .other:
            self = .notSent(isFinal: true)
        }
    }

    /// Only errors from before the request was sent prove that the server did not get it. A lost connection or a
    /// timeout does not, because the server may have answered in vain.
    private static func result(of code: URLError.Code?) -> Self {
        switch code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            .notTransmitted
        case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .secureConnectionFailed,
             .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
            .notSent(isFinal: false)
        default:
            .uncertain
        }
    }

    /// The server or a proxy refuses a request with 408, 429 and 503 before it is handled, so it is sent again later.
    /// Any other server error can also follow after the message was created.
    private static func result(ofStatusCode statusCode: Int?) -> Self {
        switch statusCode {
        case 401:
            .unauthorized
        case 408, 429, 503:
            .notSent(isFinal: false)
        case .some(400..<500):
            .notSent(isFinal: true)
        default:
            .uncertain
        }
    }
}
