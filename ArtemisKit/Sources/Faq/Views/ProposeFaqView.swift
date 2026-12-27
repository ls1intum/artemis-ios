//
//  ProposeFaqView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 02.06.25.
//

import Common
import DesignLibrary
import SharedModels
import SwiftUI

struct ProposeFaqView: View {
    @Environment(\.dismiss) var dismiss
    @Bindable var viewModel: FaqViewModel

    var body: some View {
        NavigationStack {
            Form {
                Section(.question) {
                    TextField(String(localized: .question), text: $viewModel.proposedFaq.questionTitle)
                }
                Section(.answer) {
                    TextField(String(localized: .answer), text: $viewModel.proposedFaq.questionAnswer, axis: .vertical)
                        .lineLimit(5...)
                }
                Section {
                    proposeButton
                }
            }
            .navigationTitle(.proposeFaq)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    proposeButton
                }
            }
        }
        .loadingIndicator(isLoading: $viewModel.isLoading)
        // Input would be lost without a question. The close button discards it on purpose.
        .interactiveDismissDisabled(viewModel.hasProposalInput)
        .alert(isPresented: Binding<Bool>(get: {
            viewModel.error != nil
        }, set: { newValue in
            if newValue == false {
                viewModel.error = nil
            }
        }), error: viewModel.error, actions: {})
    }

    var proposeButton: some View {
        Button(.propose, role: .confirm) {
            Task {
                await viewModel.proposeFaq()
            }
        }
        .disabled(!viewModel.canSubmitProposal)
    }
}
