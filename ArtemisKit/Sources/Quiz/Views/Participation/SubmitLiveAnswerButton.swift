//
//  SubmitLiveAnswerButton.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import DesignLibrary
import SharedModels
import SwiftUI

struct SubmitLiveAnswerButton: View {
    @Environment(QuizParticipationViewModel.self) private var viewModel

    let answer: DTO.SubmittedAnswerFromLiveClient

    @State private var isLoading = false
    @State private var isConfirmingSubmission = false

    var body: some View {
        Spacer()
            .onChange(of: answer, initial: true) {
                viewModel.saveAnswer(answer)
            }
            .toolbar {
                if viewModel.canSubmit {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            viewModel.saveAnswer(answer)
                            isConfirmingSubmission = true
                        } label: {
                            Text(.submit)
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
            .onChange(of: viewModel.canSubmit) {
                // The quiz can end while the question is open. Then there is nothing left to submit, so the question closes.
                if !viewModel.canSubmit {
                    isConfirmingSubmission = false
                }
            }
            .alert(Text(.submitQuestionTitle), isPresented: $isConfirmingSubmission) {
                Button(.submit) {
                    send(viewModel.submit)
                }
                Button(.cancel, role: .cancel) {}
            } message: {
                Text(viewModel.hasUnansweredQuestions ? .submitQuestionUnanswered : .submitQuestionMessage)
            }
            .alert(String(localized: .failedToSubmit), isPresented: .init(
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
                Button(.ok) {}
                Button(.retry) {
                    send(viewModel.retry)
                }
            }
    }

    private func send(_ request: @escaping @MainActor () async -> Void) {
        isLoading = true
        Task {
            await request()
            isLoading = false
        }
    }
}
