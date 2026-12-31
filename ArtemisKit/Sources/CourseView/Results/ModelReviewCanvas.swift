import SharedModels
import SwiftUI

/// Shows a submitted model with its feedback. The model is drawn on the device.
struct ModelReviewCanvas: View {
    private struct Input: Hashable {
        let model: String
        let dark: Bool
    }

    private enum Phase {
        case loading
        case drawn(AssessedDiagram)
        case failed
    }

    @Environment(\.colorScheme) private var colorScheme
    let model: String
    let feedback: [StudentFeedback]
    let selectedReference: String?
    let onSelect: (String) -> Void
    @State private var phase = Phase.loading

    private var highlights: [DiagramHighlight] {
        DiagramHighlight.highlights(for: feedback, selectedReference: selectedReference)
    }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .drawn(let diagram):
                DiagramPDFView(diagram: diagram, highlights: highlights, onTap: select)
                    .accessibilityRepresentation { accessibleElements(of: diagram) }
            case .failed:
                ContentUnavailableView(String(localized: .reviewModelUnavailable), systemImage: "square.3.layers.3d")
            }
        }
        .task(id: Input(model: model, dark: colorScheme == .dark)) {
            await draw()
        }
    }

    private func accessibleElements(of diagram: AssessedDiagram) -> some View {
        VStack {
            Text(.reviewAssessedDiagram)
            ForEach(diagram.regions.filter { $0.label?.isEmpty == false }) { region in
                if highlights.contains(where: { $0.elementID == region.id }) {
                    Button(region.label ?? "") { select(region.id) }
                } else {
                    Text(region.label ?? "")
                }
            }
        }
    }

    private func select(_ elementID: String) {
        if let reference = highlights.first(where: { $0.elementID == elementID })?.reference {
            onSelect(reference)
        }
    }

    private func draw() async {
        do {
            let diagram = try await AssessedDiagram.render(model: model, dark: colorScheme == .dark)
            guard !Task.isCancelled else { return }
            phase = .drawn(diagram)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }
}
