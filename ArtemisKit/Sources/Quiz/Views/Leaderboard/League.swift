//
//  League.swift
//  ArtemisKit
//

import Foundation

/// The leagues of the quiz training leaderboard, from the lowest to the highest (the "Master" league is `apex`).
enum League: CaseIterable {
    case bronze, silver, gold, diamond, apex

    /// The points that a student needs to be in this league.
    var points: Range<Int> {
        switch self {
        case .bronze: 0..<50
        case .silver: 50..<150
        case .gold: 150..<300
        case .diamond: 300..<500
        case .apex: 500..<Int.max
        }
    }

    /// The first and the last number of points of this league.
    var pointsText: String {
        guard let nextLeagueScore else {
            return String(localized: .leaguePointsFrom(points.lowerBound))
        }
        return String(localized: .leaguePointsRange(points.lowerBound, nextLeagueScore - 1))
    }

    /// The points at which the next league starts, nil in the highest league.
    var nextLeagueScore: Int? {
        self == Self.allCases.last ? nil : points.upperBound
    }

    /// The name of the image in the asset catalog.
    var assetName: String {
        switch self {
        case .bronze: "bronze"
        case .silver: "silver"
        case .gold: "gold"
        case .diamond: "diamond"
        case .apex: "master"
        }
    }

    var title: String {
        switch self {
        case .bronze: String(localized: .leagueBronze)
        case .silver: String(localized: .leagueSilver)
        case .gold: String(localized: .leagueGold)
        case .diamond: String(localized: .leagueDiamond)
        case .apex: String(localized: .leagueMaster)
        }
    }
}
