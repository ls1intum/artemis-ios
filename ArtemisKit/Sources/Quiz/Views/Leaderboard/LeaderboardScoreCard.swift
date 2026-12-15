//
//  LeaderboardScoreCard.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 06.06.26.
//

import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

struct LeaderboardScoreCard: View {
    let entry: DTO.LeaderboardEntry

    /// The selected league counts down from the highest league.
    private var league: League? {
        entry.selectedLeague
            .map { League.allCases.count - Int($0) }
            .flatMap { League.allCases.indices.contains($0) ? League.allCases[$0] : nil }
    }

    var body: some View {
        if let league {
            Section(R.string.localizable.league()) {
                HStack {
                    Image(league.assetName, bundle: .module)
                        .resizable()
                        .frame(width: .mediumImage, height: .mediumImage)

                    VStack {
                        Text(R.string.localizable.leagueTitle(league.title))
                        let pointsRange = league.points
                        Text(R.string.localizable.leaguePoints(
                            (entry.score ?? 0).formatted(),
                            pointsRange.upperBound.formatted()))
                        ProgressView(value: Float(Int(entry.score ?? 0) - pointsRange.lowerBound),
                                     total: Float(pointsRange.upperBound - pointsRange.lowerBound))
                    }

                    Spacer()

                    NavigationLink {
                        LeagueInfoView()
                    } label: {
                        Label(R.string.localizable.info(), systemImage: "info.circle")
                    }
                    .font(.title)
                    .labelStyle(.iconOnly)
                    .navigationLinkIndicatorVisibility(.hidden)
                    .foregroundStyle(.link)
                }
            }
        }
    }
}
