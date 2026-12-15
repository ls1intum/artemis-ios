//
//  QuizSubmissionStatusIndicator.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 13.07.26.
//

import DesignLibrary
import RswiftResources
import SwiftUI

struct QuizSubmissionStatusIndicator: View {
    @Environment(QuizParticipationViewModel.self) private var viewModel

    var body: some View {
        VStack(spacing: 0) {
            Text("\(R.string.localizable.question()) \(viewModel.selectedQuestion + 1)/\(viewModel.questionCount)")
                .fixedSize()
            if viewModel.isLiveQuiz && !viewModel.hasSubmitted {
                let loc = R.string.localizable
                Text("\(loc.status()): \(viewModel.savedResults || viewModel.submissionSuccessful == true ? loc.saved() : loc.unsaved())")
                    .font(.footnote)
                    .fixedSize()
            }
        }
        .padding(.horizontal, .m)
        .fixedSize()
    }
}
