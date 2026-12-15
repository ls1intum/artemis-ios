//
//  SubmitTrainingAnswerButton.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import Foundation
import RswiftResources
import SharedModels
import SwiftUI

struct SubmitTrainingAnswerButton: View {
    @Environment(QuizTrainingViewModel.self) private var viewModel

    let questionId: Int64?
    let isRated: Bool?
    let answer: DTO.SubmittedAnswerFromLiveClient

    var body: some View {
        Color.clear
            .frame(height: 0)
            .onAppear { viewModel.updateDraft(answer) }
            .onChange(of: answer) { _, newAnswer in viewModel.updateDraft(newAnswer) }
            .toolbar {
                if viewModel.phase == .answering || viewModel.phase == .submitting {
                    ToolbarItem(placement: .bottomBar) {
                        Button(action: submit) {
                            if viewModel.phase == .submitting {
                                ProgressView(R.string.localizable.trainingSubmitting())
                            } else {
                                Text(R.string.localizable.submit())
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(viewModel.phase == .submitting || questionId == nil || isRated == nil)
                    }
                }
            }
    }

    private func submit() {
        guard let questionId, let isRated else { return }
        Task { await viewModel.submitAnswer(questionId: questionId, isRated: isRated, answer: answer) }
    }
}
