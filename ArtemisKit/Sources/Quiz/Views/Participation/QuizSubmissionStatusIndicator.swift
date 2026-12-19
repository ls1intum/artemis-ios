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
            Text("\(String(localized: .question)) \(viewModel.selectedQuestion + 1)/\(viewModel.questionCount)")
                .fixedSize()
            if viewModel.isLiveQuiz && !viewModel.hasSubmitted {
                Text("\(String(localized: .status)): \(viewModel.savedResults || viewModel.submissionSuccessful == true ? String(localized: .saved) : String(localized: .unsaved))")
                    .font(.footnote)
                    .fixedSize()
            }
        }
        .padding(.horizontal, .m)
        .fixedSize()
    }
}
