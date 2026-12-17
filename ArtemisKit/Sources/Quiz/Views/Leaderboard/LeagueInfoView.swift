//
//  LeagueInfoView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 20.06.26.
//

import DesignLibrary
import SwiftUI

struct LeagueInfoView: View {
    var body: some View {
        List {
            Section(.aboutTraining) {
                Text(.aboutTrainingText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }

            Section(.leaguesAndScoring) {
                Text(.leaguesDetail1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    .listRowSeparator(.hidden)

                Grid(horizontalSpacing: .l) {
                    ForEach(League.allCases, id: \.self) { league in
                        GridRow {
                            Image(league.assetName, bundle: .module)

                            Text(league.title)
                                .gridColumnAlignment(.leading)

                            let range = league.points
                            if range.upperBound == Int.max {
                                Text("\(range.lowerBound)+")
                                    .gridColumnAlignment(.leading)
                            } else {
                                Text("\(range.lowerBound) - \(range.upperBound)")
                                    .gridColumnAlignment(.leading)
                            }
                        }
                        .font(.title3)
                    }
                }
                .listRowSeparator(.hidden)

                Text(.leaguesDetail2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    .listRowSeparator(.hidden)
            }
        }
        .navigationTitle(.quizTraining)
        .toolbarTitleDisplayMode(.inline)
    }
}
