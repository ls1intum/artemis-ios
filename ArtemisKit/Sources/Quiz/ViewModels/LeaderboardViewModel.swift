//
//  LeaderboardViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 06.06.26.
//

import Common
import Foundation
import SharedModels

@MainActor
@Observable
class LeaderboardViewModel {
    let courseId: Int
    private let quizService: QuizService

    var leaderboardData: DataState<DTO.LeaderboardWithCurrentUserEntry> = .loading

    /// The leaderboard setting of the user, `nil` while it is unknown.
    private(set) var isVisibleInLeaderboard: Bool?
    private(set) var isUpdatingVisibility = false
    private(set) var visibilityUpdateFailed = false
    private var hasChosenVisibility = false

    /// A user who never made a choice is asked once, before their name appears anywhere.
    var needsVisibilityChoice: Bool {
        !hasChosenVisibility && leaderboardData.value?.hasUserSetSettings == false
    }

    init(courseId: Int, quizService: QuizService = QuizServiceFactory.shared) {
        self.courseId = courseId
        self.quizService = quizService
    }

    func loadLeaderboard() async {
        leaderboardData = await quizService.loadLeaderboard(courseId: courseId)
        guard leaderboardData.value != nil else { return }
        if case .done(let isVisible) = await quizService.loadLeaderboardVisibility() {
            isVisibleInLeaderboard = isVisible
        }
    }

    func setVisibility(_ isVisible: Bool) async {
        guard !isUpdatingVisibility else { return }
        isUpdatingVisibility = true
        visibilityUpdateFailed = false
        defer { isUpdatingVisibility = false }
        switch await quizService.updateLeaderboardVisibility(isVisible) {
        case .done:
            isVisibleInLeaderboard = isVisible
            hasChosenVisibility = true
        case .loading, .failure:
            visibilityUpdateFailed = true
        }
    }
}
