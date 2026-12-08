//
//  IrisSolutionOfferView.swift
//  ArtemisKit
//

import DesignLibrary
import SwiftUI

/// The buttons of a solution offer. The first one is the suggested choice;
/// once the student chose, only the chosen button remains.
struct IrisSolutionOfferView: View {
    let offer: IrisSolutionOffer
    let isChoiceEnabled: (IrisSolutionChoice) -> Bool
    let onChoose: (IrisSolutionChoice) -> Void

    private var shownChoices: [IrisSolutionChoice] {
        offer.selectedChoice.map { [$0] } ?? offer.knownChoices
    }

    var body: some View {
        // Side by side while the labels fit, stacked at large text sizes and on narrow screens.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: .m) {
                buttons
            }
            VStack(alignment: .leading, spacing: .m) {
                buttons
            }
        }
        .controlSize(.large)
    }

    private var buttons: some View {
        ForEach(Array(shownChoices.enumerated()), id: \.element) { index, choice in
            ChoiceButton(choice: choice,
                         isSuggested: index == 0,
                         isSelected: offer.selectedChoice == choice) {
                onChoose(choice)
            }
            .disabled(!isChoiceEnabled(choice))
        }
    }
}

private struct ChoiceButton: View {
    let choice: IrisSolutionChoice
    let isSuggested: Bool
    let isSelected: Bool
    let action: () -> Void

    private var label: String {
        switch choice {
        case .tryMyself:
            R.string.localizable.solutionChoiceTryMyself()
        case .showSolution:
            R.string.localizable.solutionChoiceShowSolution()
        case .summarize:
            R.string.localizable.solutionChoiceSummarize()
        case .skipSummary:
            R.string.localizable.solutionChoiceSkipSummary()
        case .unknown:
            // Filtered out by `IrisSolutionOffer.knownChoices`.
            ""
        }
    }

    var body: some View {
        Group {
            if isSuggested {
                Button(label, action: action)
                    .buttonStyle(.borderedProminent)
            } else {
                Button(label, action: action)
                    .buttonStyle(.bordered)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
