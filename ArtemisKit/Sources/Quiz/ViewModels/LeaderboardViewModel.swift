//
//  LeaderboardViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 06.06.26.
//

import Common
import Foundation
import SharedModels

@Observable
class LeaderboardViewModel {
    let courseId: Int
    private let quizService: QuizService

    var leaderboardData: DataState<DTO.LeaderboardWithCurrentUserEntry> = .loading

    init(courseId: Int, quizService: QuizService = QuizServiceFactory.shared) {
        self.courseId = courseId
        self.quizService = quizService
    }

    func loadLeaderboard() async {
        leaderboardData = await quizService.loadLeaderboard(courseId: courseId)
    }
}
