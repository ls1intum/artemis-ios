//
//  QuizTraingQuestionsView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import DesignLibrary
import SharedModels
import SwiftUI

struct QuizTraingQuestionsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var viewModel: QuizTrainingViewModel

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(.quizTraining)
            .navigationSubtitle(viewModel.navigationSubtitle ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled()
            // We need to inject it as both types, otherwise @Environment only finds subclasses
            .environment(viewModel as QuizViewModel)
            .environment(viewModel)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close, action: finish)
                        .accessibilityLabel(String(localized: .trainingFinish))
                        .disabled(viewModel.phase == .submitting)
                }
                if let score = viewModel.currentScore {
                    ToolbarItem(placement: .topBarTrailing) {
                        ScoreBadge(reached: score.reached, total: score.total)
                    }
                }
            }
            .task { await viewModel.loadQuestions() }
            .onAppear { viewModel.validateSession() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { viewModel.validateSession() }
            }
    }

    @ViewBuilder private var content: some View {
        switch viewModel.phase {
        case .idle, .loading:
            ProgressView(String(localized: .trainingLoading))
        case .answering, .submitting, .evaluated, .uncertain:
            if let presentation = viewModel.presentation {
                QuizQuestionView(question: presentation.question)
                    .id("\(presentation.question.id ?? -1):\(viewModel.hasSubmitted)")
            }
        case .unratedConfirmation:
            TrainingStatusView(title: String(localized: .trainingPractice),
                               message: String(localized: .trainingPracticeInfo),
                               symbol: "book") {
                Button(.trainingPracticeContinue) { viewModel.acceptUnratedPractice() }
                    .buttonStyle(.borderedProminent)
                finishButton
            }
        case .summary:
            summary
        case .pageFailure:
            TrainingStatusView(title: String(localized: .trainingPageError),
                               message: String(localized: .trainingPageInfo),
                               symbol: "wifi.exclamationmark") {
                Button(.retry) { Task { await viewModel.retryPage() } }
                    .buttonStyle(.borderedProminent)
                finishButton
            }
        case .revisionRequired:
            TrainingStatusView(title: String(localized: .trainingRevisionTitle),
                               message: String(localized: .trainingRevisionInfo),
                               symbol: "arrow.clockwise") {
                Button(.trainingRevisionStart) { Task { await viewModel.startFreshRevision() } }
                    .buttonStyle(.borderedProminent)
                finishButton
            }
        case .empty:
            TrainingStatusView(title: String(localized: .trainingEmptyTitle),
                               message: String(localized: .trainingEmptyInfo),
                               symbol: "books.vertical") {
                Button(.retry) { Task { await viewModel.startFreshRevision() } }
                    .buttonStyle(.bordered)
                finishButton
            }
        case .accessLost:
            TrainingStatusView(title: String(localized: .trainingAccessTitle),
                               message: String(localized: .trainingAccessInfo),
                               symbol: "lock") {
                finishButton
            }
        }
    }

    private var summary: some View {
        TrainingStatusView(title: String(localized: .trainingSummary),
                           message: String(localized: .trainingSummaryInfo),
                           symbol: "checkmark.circle") {
            Text(String(localized: .trainingAnsweredCount(viewModel.confirmedCount)))
                .font(.title3.bold())
            LabeledContent(.trainingSummaryRated, value: viewModel.ratedCount.formatted())
            LabeledContent(.trainingSummaryPractice,
                           value: (viewModel.confirmedCount - viewModel.ratedCount).formatted())
            Button(.trainingContinue) { Task { await viewModel.continueTraining() } }
                .buttonStyle(.borderedProminent)
            finishButton
        }
    }

    private var finishButton: some View {
        Button(.trainingFinish, action: finish)
            .buttonStyle(.bordered)
    }

    private func finish() {
        viewModel.finish()
        dismiss()
    }
}

private struct ScoreBadge: View {
    let reached: Double
    let total: Double

    var body: some View {
        let percent = total > 0 ? reached / total : 0
        Button {
            // This needs to be a button, otherwise .tint has no effect
        } label: {
            Text(String(localized: .leaguePoints(reached.formatted(.number), total.formatted(.number))))
                .padding(.horizontal, .s)
        }
        .buttonStyle(.borderedProminent)
        .tint(percent > 0.8 ? .green : percent > 0.4 ? .yellow : .red)
    }
}
