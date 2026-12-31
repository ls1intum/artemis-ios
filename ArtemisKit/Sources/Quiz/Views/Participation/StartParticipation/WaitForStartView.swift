//
//  WaitForStartView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 13.07.26.
//

import DesignLibrary
import SharedModels
import SwiftUI

struct WaitForQuizStartView: View {
    @Bindable var viewModel: QuizParticipationViewModel

    var body: some View {
        VStack(alignment: .center, spacing: .m) {
            ProgressView()
                .progressViewStyle(.circular)
                .controlSize(.large)

            Text(.waitingForStart)
                .font(.title2)
            Text(.waitingForStartDetail)
                .font(.footnote)
                .padding(.bottom)

            if let isConnected = viewModel.isConnected {
                Label(isConnected ? .connected : .notConnected, systemImage: isConnected ? "checkmark.circle" : "wifi.slash")
                    .font(.footnote)
            }

            Button(.refresh) {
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

            let title = mode == .individual ? String(localized: .waitingForEndIndividual) : String(localized: .waitingForEnd)
            let detail = mode == .individual ? String(localized: .waitingForEndIndividualDetail) : String(localized: .waitingForEndDetail)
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
