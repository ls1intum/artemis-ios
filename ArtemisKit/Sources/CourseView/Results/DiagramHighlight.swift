import SharedModels
import UIKit

/// The assessment of one element, shown as an outline in the diagram.
struct DiagramHighlight: Equatable {
    let elementID: String
    let reference: String
    let isPositive: Bool?
    let isSelected: Bool

    /// Feedback refers to an element by its ID, usually with the element type in front: `Class:1234`.
    static func elementID(of reference: String) -> String {
        reference.firstIndex(of: ":").map { String(reference[reference.index(after: $0)...]) } ?? reference
    }

    static func highlights(for feedback: [StudentFeedback], selectedReference: String?) -> [DiagramHighlight] {
        feedback.compactMap { item in
            guard let reference = item.reference else { return nil }
            return DiagramHighlight(elementID: elementID(of: reference),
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
    var lineWidth: CGFloat { isSelected ? 6 : 3 }
}
