//
//  WaitForStartView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 13.07.26.
//

import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

struct WaitForQuizStartView: View {
    @Bindable var viewModel: QuizParticipationViewModel

    var body: some View {
        VStack(alignment: .center, spacing: .m) {
            ProgressView()
                .progressViewStyle(.circular)
                .controlSize(.large)

            Text(R.string.localizable.waitingForStart())
                .font(.title2)
            Text(R.string.localizable.waitingForStartDetail())
                .font(.footnote)
                .padding(.bottom)

            Button(R.string.localizable.refresh()) {
                Task {
                    await viewModel.startParticipation()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.loadingQuizStart)
            .loadingIndicator(isLoading: $viewModel.loadingQuizStart)
        }
        .padding()
        .background(Color.Artemis.artemisBlue.opacity(0.5), in: .rect(cornerRadius: .l))
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .onDisappear {
            viewModel.onSyncDisappear()
        }
    }
}

struct WaitForQuizEndView: View {
    let mode: QuizMode?

    var body: some View {
        VStack(alignment: .center, spacing: .m) {
            ProgressView()
                .progressViewStyle(.circular)
                .controlSize(.large)

            let loc = R.string.localizable
            let title = mode == .individual ? loc.waitingForEndIndividual() : loc.waitingForEnd()
            let detail = mode == .individual ? loc.waitingForEndIndividualDetail() : loc.waitingForEndDetail()
            Text(title)
                .font(.title2)
            Text(detail)
                .font(.footnote)
                .padding(.bottom)
        }
        .padding()
        .background(Color.Artemis.artemisBlue.opacity(0.5), in: .rect(cornerRadius: .l))
        .background(.background, in: .rect(cornerRadius: .l))
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}
