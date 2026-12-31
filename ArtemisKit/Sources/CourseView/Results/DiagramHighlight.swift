import SharedModels
import UIKit

/// The assessment of one element, shown as an outline in the diagram.
struct DiagramHighlight: Equatable {
    let elementID: String
    let reference: String
    let isPositive: Bool?
    let isSelected: Bool

    /// Feedback on an element that the diagram does not contain has no highlight.
    static func highlights(for feedback: [StudentFeedback], selectedReference: String?, in diagram: AssessedDiagram) -> [DiagramHighlight] {
        feedback.compactMap { item in
            guard let reference = item.reference, let region = diagram.region(for: reference) else { return nil }
            return DiagramHighlight(elementID: region.id,
                                    reference: reference,
                                    isPositive: item.credits.map { $0 == 0 ? nil : $0 > 0 } ?? item.positive,
                                    isSelected: reference == selectedReference)
        }
    }

    var color: UIColor {
        switch isPositive {
        case true: .systemGreen
        case false: .systemRed
        case nil: .systemBlue
        }
    }

    /// The selected element differs by the width of its outline and not only by color.
    /// A wide diagram is shrunk to the width of the screen, so its outlines are drawn wider to stay visible.
    func lineWidth(pageWidth: CGFloat) -> CGFloat {
        max(3, pageWidth / 240) * (isSelected ? 2 : 1)
    }
}
