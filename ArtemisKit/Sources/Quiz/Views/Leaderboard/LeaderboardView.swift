//
//  LeaderboardView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 06.06.26.
//

import DesignLibrary
import Extensions
import RswiftResources
import SharedModels
import SwiftUI

struct LeaderboardView: View {

    @Bindable var viewModel: LeaderboardViewModel

    var body: some View {
        DataStateView(data: $viewModel.leaderboardData) {
            await viewModel.loadLeaderboard()
        } content: { leaderboard in
            LeaderboardScoreCard(entry: leaderboard.currentUserEntry)
            CurrentUserEntry(leaderboard: leaderboard)
            LeaderboardVisibilitySection(viewModel: viewModel)

            Section(R.string.localizable.leaderboard()) {
                ForEach(leaderboard.leaderboardEntries, id: \.userId) { entry in
                    LeaderboardEntryView(entry: entry)
                }
            }
        }
        .task(id: "loadLeaderboard") {
            await viewModel.loadLeaderboard()
        }
    }
}

private struct LeaderboardVisibilitySection: View {
    @Bindable var viewModel: LeaderboardViewModel

    var body: some View {
        if viewModel.needsVisibilityChoice || viewModel.isVisibleInLeaderboard != nil {
            section
        }
    }

    private var section: some View {
        Section(R.string.localizable.leaderboardPrivacyTitle()) {
            if viewModel.needsVisibilityChoice {
                Text(R.string.localizable.leaderboardPrivacyInfo())
                    .foregroundStyle(.secondary)
                Button(R.string.localizable.leaderboardPrivacyPrivate()) {
                    Task { await viewModel.setVisibility(false) }
                }
                Button(R.string.localizable.leaderboardPrivacyPublic()) {
                    Task { await viewModel.setVisibility(true) }
                }
            } else if let isVisible = viewModel.isVisibleInLeaderboard {
                Toggle(R.string.localizable.leaderboardPrivacyToggle(), isOn: Binding(
                    get: { isVisible },
                    set: { newValue in Task { await viewModel.setVisibility(newValue) } }))
            }
            if viewModel.visibilityUpdateFailed {
                Text(R.string.localizable.leaderboardPrivacyError())
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(viewModel.isUpdatingVisibility)
    }
}

private struct CurrentUserEntry: View {
    let entry: DTO.LeaderboardEntry

    init(leaderboard: DTO.LeaderboardWithCurrentUserEntry) {
        entry = leaderboard.leaderboardEntries.first {
            $0.userId == leaderboard.currentUserEntry.userId
        } ?? leaderboard.currentUserEntry
    }

    var body: some View {
        Section(R.string.localizable.yourRanking()) {
            LeaderboardEntryView(entry: entry)
        }
    }
}

private struct LeaderboardEntryView: View {
    let entry: DTO.LeaderboardEntry

    var body: some View {
        HStack(spacing: .l) {
            if let rank = entry.rank {
                Text("#\(rank)")
                    .font(.largeTitle.bold().monospacedDigit())
            }

            ArtemisAsyncImage(imageURL: entry.imagePath) {
                ProfilePictureInitialsView(name: entry.userName,
                                           userId: "\(entry.userId ?? 0)",
                                           size: .xl)
            }
            .frame(width: .xl, height: .xl)
            .clipShape(.rect(cornerRadius: .m))

            VStack(alignment: .leading) {
                Text(entry.userName)
                    .lineLimit(1)
                Text(R.string.localizable.scoreValue((entry.score ?? 0).formatted()))
            }
        }
    }
}

extension DTO.LeaderboardEntry: WithImage {}
