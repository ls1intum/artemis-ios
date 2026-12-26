//
//  QuizSubmissionStatusIndicator.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 13.07.26.
//

import DesignLibrary
import SwiftUI

struct QuizSubmissionStatusIndicator: View {
    @Environment(QuizParticipationViewModel.self) private var viewModel

    var body: some View {
        VStack(spacing: 0) {
            Text(String(localized: .quizQuestionOfCount(viewModel.selectedQuestion + 1, viewModel.questionCount)))
                .fixedSize()
            if viewModel.isLiveQuiz && !viewModel.hasSubmitted {
                Text(viewModel.savedResults || viewModel.submissionSuccessful == true ? .quizStatusSaved : .quizStatusUnsaved)
                    .font(.footnote)
                    .fixedSize()
            }
        }
        .padding(.horizontal, .m)
        .fixedSize()
    }
}
