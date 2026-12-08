//
//  IrisRateLimitInformation.swift
//  ArtemisKit
//
//  Created by Senan Aslan on 09.05.26.
//

struct IrisRateLimitInformation: Codable, Hashable {
    let currentMessageCount: Int
    let rateLimit: Int
    let rateLimitTimeframeHours: Int
}

extension IrisRateLimitInformation {
    /// Mirrors the server's `IrisRateLimitInformation.isRateLimitExceeded`:
    /// a limit of `-1` is unlimited and a limit of `0` blocks every request.
    var isExceeded: Bool {
        switch rateLimit {
        case -1:
            false
        case 0:
            true
        default:
            currentMessageCount >= rateLimit
        }
    }
}
