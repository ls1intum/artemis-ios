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
        case empty
        case failed
    }

    @Environment(\.colorScheme) private var colorScheme
    let model: String
    let feedback: [StudentFeedback]
    let selectedReference: String?
    let onSelect: (String) -> Void
    @State private var phase = Phase.loading

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .drawn(let diagram):
                let highlights = DiagramHighlight.highlights(for: feedback, selectedReference: selectedReference, in: diagram)
                DiagramPDFView(diagram: diagram, highlights: highlights) { select($0, in: highlights) }
                    .accessibilityRepresentation { accessibleElements(of: diagram, highlights: highlights) }
            case .empty:
                ContentUnavailableView(String(localized: .reviewModelEmpty), systemImage: "square.3.layers.3d")
            case .failed:
                ContentUnavailableView(String(localized: .reviewModelUnavailable), systemImage: "square.3.layers.3d")
            }
        }
        .task(id: Input(model: model, dark: colorScheme == .dark)) {
            await draw()
        }
    }

    private func accessibleElements(of diagram: AssessedDiagram, highlights: [DiagramHighlight]) -> some View {
        VStack {
            Text(.reviewAssessedDiagram)
            ForEach(diagram.regions) { region in
                let name = region.label ?? ""
                if let highlight = highlights.first(where: { $0.elementID == region.id }) {
                    // Many relationships have no name, but their feedback must be reachable.
                    Button(name.isEmpty ? String(localized: .reviewUnnamedElement) : name) { onSelect(highlight.reference) }
                        .accessibilityAddTraits(highlight.isSelected ? .isSelected : [])
                } else if !name.isEmpty {
                    Text(name)
                }
            }
        }
    }

    private func select(_ elementID: String, in highlights: [DiagramHighlight]) {
        if let highlight = highlights.first(where: { $0.elementID == elementID }) {
            onSelect(highlight.reference)
        }
    }

    private func draw() async {
        do {
            let diagram = try await AssessedDiagram.render(model: model, dark: colorScheme == .dark)
            guard !Task.isCancelled else { return }
            phase = .drawn(diagram)
        } catch AssessedDiagram.RenderError.noElements {
            guard !Task.isCancelled else { return }
            phase = .empty
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }
}
