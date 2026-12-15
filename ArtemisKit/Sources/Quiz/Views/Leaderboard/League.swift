//
//  League.swift
//  ArtemisKit
//

import Foundation
import RswiftResources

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
        case .bronze: R.string.localizable.leagueBronze()
        case .silver: R.string.localizable.leagueSilver()
        case .gold: R.string.localizable.leagueGold()
        case .diamond: R.string.localizable.leagueDiamond()
        case .apex: R.string.localizable.leagueMaster()
        }
    }
}
