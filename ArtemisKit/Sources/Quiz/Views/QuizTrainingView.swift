//
//  QuizTrainingView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 01.06.26.
//

import Common
import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

public struct QuizTrainingView: View {

    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: LeaderboardViewModel
    /// Owned here so that leaving the questions and coming back resumes the same session.
    @State private var session: QuizTrainingViewModel

    let courseId: Int

    public init(courseId: Int, scorePrecision: Int = 1) {
        self.courseId = courseId
        self._viewModel = State(initialValue: LeaderboardViewModel(courseId: courseId))
        self._session = State(initialValue: QuizTrainingViewModel(courseId: courseId, scorePrecision: scorePrecision))
    }

    public var body: some View {
        NavigationStack {
            List {
                LeaderboardView(viewModel: viewModel)
            }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .navigationTitle(R.string.localizable.quizTraining())
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    NavigationLink {
                        QuizTraingQuestionsView(viewModel: session)
                    } label: {
                        HStack(alignment: .center, spacing: .m) {
                            Image(systemName: "dumbbell")
                            Text(session.hasActiveSession
                                 ? R.string.localizable.resumeTraining()
                                 : R.string.localizable.startTraining())
                        }
                        .padding(.trailing, .s)
                    }
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.glassProminent)
                    .disabled(!canStartRated && !session.hasActiveSession)
                }
            }
        }
    }

    var canStartRated: Bool {
        guard let leaderboard = viewModel.leaderboardData.value else { return false }
        return leaderboard.currentUserEntry.dueDate < leaderboard.currentTime
    }
}
