//
//  SubmitLiveAnswerButton.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

struct SubmitLiveAnswerButton: View {
    @Environment(QuizParticipationViewModel.self) private var viewModel

    let answer: DTO.SubmittedAnswerFromLiveClient

    @State private var isLoading = false

    var body: some View {
        Spacer()
            .onChange(of: answer, initial: true) {
                viewModel.saveAnswer(answer)
            }
            .toolbar {
                if viewModel.answers.count >= viewModel.questionCount && viewModel.submissionSuccessful != true {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            viewModel.saveAnswer(answer)
                            submit()
                        } label: {
                            Text(R.string.localizable.submit())
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(isLoading)
                        .loadingIndicator(isLoading: $isLoading)
                    }
                }

                ToolbarItem(placement: .bottomBar) {
                    Button {
                        viewModel.saveAnswer(answer)
                        viewModel.previousQuestion()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                }

                ToolbarSpacer(.flexible, placement: .bottomBar)

                ToolbarItem(placement: .bottomBar) {
                    QuizSubmissionStatusIndicator()
                }

                ToolbarSpacer(.flexible, placement: .bottomBar)

                ToolbarItem(placement: .bottomBar) {
                    Button {
                        viewModel.saveAnswer(answer)
                        viewModel.nextQuestion()
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                }
            }
            .alert(R.string.localizable.failedToSubmit(), isPresented: .init(
                get: {
                    if let success = viewModel.submissionSuccessful, !success {
                        return true
                    } else {
                        return false
                    }
                }, set: { newValue in
                    if !newValue {
                        viewModel.submissionSuccessful = nil
                    }
                })
            ) {
                Button(R.string.localizable.ok()) {}
                Button(R.string.localizable.retry()) {
                    submit()
                }
            }
    }

    func submit() {
        isLoading = true
        Task {
            await viewModel.submit()
            isLoading = false
        }
    }
}
