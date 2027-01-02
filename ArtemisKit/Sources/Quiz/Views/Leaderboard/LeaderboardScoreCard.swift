//
//  LeaderboardScoreCard.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 06.06.26.
//

import DesignLibrary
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
            Section(.league) {
                HStack {
                    Image(league.assetName, bundle: .module)
                        .resizable()
                        .frame(width: .mediumImage, height: .mediumImage)
                        // The title next to it names the league.
                        .accessibilityHidden(true)

                    VStack {
                        Text(String(localized: .leagueTitle(league.title)))
                        let score = entry.score ?? 0
                        if let nextLeagueScore = league.nextLeagueScore {
                            let lowerBound = league.points.lowerBound
                            Text(String(localized: .leaguePoints(score.formatted(), nextLeagueScore.formatted())))
                            ProgressView(value: Float(Int(score) - lowerBound),
                                         total: Float(nextLeagueScore - lowerBound))
                        } else {
                            Text(String(localized: .scoreValue(score.formatted())))
                        }
                    }

                    Spacer()

                    NavigationLink {
                        LeagueInfoView()
                    } label: {
                        Label(.info, systemImage: "info.circle")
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
