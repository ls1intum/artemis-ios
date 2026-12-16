//
//  QuizTraingQuestionsView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

struct QuizTraingQuestionsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var viewModel: QuizTrainingViewModel

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(R.string.localizable.quizTraining())
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled()
            // We need to inject it as both types, otherwise @Environment only finds subclasses
            .environment(viewModel as QuizViewModel)
            .environment(viewModel)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(R.string.localizable.trainingFinish(), action: finish)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel(R.string.localizable.trainingActions())
                    }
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
            ProgressView(R.string.localizable.trainingLoading())
        case .answering, .submitting, .evaluated, .uncertain:
            if let presentation = viewModel.presentation {
                QuizQuestionView(question: presentation.question)
                    .id("\(presentation.question.id ?? -1):\(viewModel.hasSubmitted)")
            }
        case .unratedConfirmation:
            TrainingStatusView(title: R.string.localizable.trainingPractice(),
                               message: R.string.localizable.trainingPracticeInfo(),
                               symbol: "book") {
                Button(R.string.localizable.trainingPracticeContinue()) { viewModel.acceptUnratedPractice() }
                    .buttonStyle(.borderedProminent)
                finishButton
            }
        case .summary:
            summary
        case .pageFailure:
            TrainingStatusView(title: R.string.localizable.trainingPageError(),
                               message: R.string.localizable.trainingPageInfo(),
                               symbol: "wifi.exclamationmark") {
                Button(R.string.localizable.retry()) { Task { await viewModel.retryPage() } }
                    .buttonStyle(.borderedProminent)
                finishButton
            }
        case .revisionRequired:
            TrainingStatusView(title: R.string.localizable.trainingRevisionTitle(),
                               message: R.string.localizable.trainingRevisionInfo(),
                               symbol: "arrow.clockwise") {
                Button(R.string.localizable.trainingRevisionStart()) { Task { await viewModel.startFreshRevision() } }
                    .buttonStyle(.borderedProminent)
                finishButton
            }
        case .empty:
            TrainingStatusView(title: R.string.localizable.trainingEmptyTitle(),
                               message: R.string.localizable.trainingEmptyInfo(),
                               symbol: "books.vertical") {
                Button(R.string.localizable.retry()) { Task { await viewModel.startFreshRevision() } }
                    .buttonStyle(.bordered)
                finishButton
            }
        case .accessLost:
            TrainingStatusView(title: R.string.localizable.trainingAccessTitle(),
                               message: R.string.localizable.trainingAccessInfo(),
                               symbol: "lock") {
                finishButton
            }
        }
    }

    private var summary: some View {
        TrainingStatusView(title: R.string.localizable.trainingSummary(),
                           message: R.string.localizable.trainingSummaryInfo(),
                           symbol: "checkmark.circle") {
            Text(R.string.localizable.trainingAnsweredCount(viewModel.confirmedCount))
                .font(.title3.bold())
            LabeledContent(R.string.localizable.trainingSummaryRated(), value: viewModel.ratedCount.formatted())
            LabeledContent(R.string.localizable.trainingSummaryPractice(),
                           value: (viewModel.confirmedCount - viewModel.ratedCount).formatted())
            Button(R.string.localizable.trainingContinue()) { Task { await viewModel.continueTraining() } }
                .buttonStyle(.borderedProminent)
            finishButton
        }
    }

    private var finishButton: some View {
        Button(R.string.localizable.trainingFinish(), action: finish)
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
            Text(R.string.localizable.leaguePoints(reached.formatted(.number), total.formatted(.number)))
                .padding(.horizontal, .s)
        }
        .buttonStyle(.borderedProminent)
        .tint(percent > 0.8 ? .green : percent > 0.4 ? .yellow : .red)
    }
}
