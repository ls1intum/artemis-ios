//
//  QuizParticipationView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.07.26.
//

import DesignLibrary
import SharedModels
import SwiftUI

public struct QuizParticipationView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel: QuizParticipationViewModel
    @State private var showDismissConfirmation = false

    public init(exercise: QuizExercise, courseId: Int) {
        self._viewModel = State(initialValue: .init(exercise: exercise, courseId: courseId))
    }

    public var body: some View {
        NavigationStack {
            DataStateView(data: $viewModel.participation) {
                await viewModel.startParticipation()
            } content: { participation in
                QuizParticipation(participation: participation)
            }
            // We need both types, otherwise @Environment only finds the subclass
            .environment(viewModel as QuizViewModel)
            .environment(viewModel)
            .task(id: "startParticipation") {
                await viewModel.startParticipation()
            }
            .task(id: "refreshAfterReconnects") {
                await viewModel.refreshAfterReconnects()
            }
            .navigationTitle(viewModel.exercise.title ?? "")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .cancel) {
                        if viewModel.submissionSuccessful != true {
                            showDismissConfirmation = true
                        } else {
                            dismiss()
                        }
                    }
                    .confirmationDialog(String(localized: .notSubmittedWarning), isPresented: $showDismissConfirmation, titleVisibility: .visible) {
                        Button(.close) {
                            dismiss()
                        }
                    }
                }
            }
            .opacity(viewModel.waitingForResults ? 0.5 : 1)
            .allowsHitTesting(!viewModel.waitingForResults)
            .accessibilityHidden(viewModel.waitingForResults)
        }
        .interactiveDismissDisabled()
        .onDisappear {
            Task {
                await viewModel.close()
            }
        }
        .overlay {
            if viewModel.waitingForResults {
                WaitForQuizEndView(mode: viewModel.exercise.quizMode)
            }
        }
    }
}

private struct QuizParticipation: View {
    @Environment(QuizParticipationViewModel.self) private var viewModel

    @State private var startDate = Date.now
    let participation: DTO.StudentQuizParticipation

    var body: some View {
        switch participation {
        case .liveQuiz(let quiz):
            let duration = Double(quiz.exercise?.duration ?? 0)
            let batch = quiz.exercise?.quizBatches?.last
            let startTime = startTime(of: batch)
            if let questions = quiz.exercise?.quizQuestions {
                QuizView(startTime: startTime,
                         endTime: startTime?.addingTimeInterval(duration),
                         questionsWithoutSolution: questions)
            } else {
                StartQuizView()
            }
        case .afterQuizEnd(let quiz):
            let duration = Double(quiz.exercise?.duration ?? 0)
            let batch = quiz.exercise?.quizBatches?.last
            let startTime = startTime(of: batch)
            if let questions = quiz.exercise?.quizQuestions {
                QuizView(startTime: startTime,
                         endTime: startTime?.addingTimeInterval(duration),
                         questionsWithSolution: questions)
            } else {
                StartQuizView()
            }
        default:
            StartQuizView()
        }
    }

    /// Practice starts when the quiz is opened, a live quiz when the server says so.
    private func startTime(of batch: DTO.QuizBatch?) -> Date? {
        viewModel.isLiveQuiz ? batch?.startTime.map(viewModel.deviceDate) : startDate
    }
}
