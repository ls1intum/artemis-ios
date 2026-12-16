import DesignLibrary
import RswiftResources
import SwiftUI

/// The buttons of a solution offer. The first one is the suggested choice.
/// Once the student chose, the choice is shown with a checkmark instead.
struct IrisSolutionOfferView: View {
    let offer: IrisSolutionOffer
    let isChoiceEnabled: (IrisSolutionChoice) -> Bool
    let onChoose: (IrisSolutionChoice) -> Void

    var body: some View {
        if let selected = offer.selectedChoice {
            Label(selected.label, systemImage: "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else if !offer.knownChoices.isEmpty {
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
    }

    private var buttons: some View {
        ForEach(offer.knownChoices, id: \.self) { choice in
            ChoiceButton(label: choice.label, isSuggested: choice == offer.knownChoices.first) {
                onChoose(choice)
            }
            .disabled(!isChoiceEnabled(choice))
        }
    }
}

private struct ChoiceButton: View {
    let label: String
    let isSuggested: Bool
    let action: () -> Void

    var body: some View {
        if isSuggested {
            Button(label, action: action)
                .buttonStyle(.borderedProminent)
        } else {
            Button(label, action: action)
                .buttonStyle(.bordered)
        }
    }
}

private extension IrisSolutionChoice {
    var label: String {
        switch self {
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
}
