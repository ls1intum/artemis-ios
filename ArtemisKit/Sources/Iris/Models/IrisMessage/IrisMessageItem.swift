import Foundation

/// One thing the chat shows for a message: a block of text, the buttons of a solution
/// offer, the marker of a point-out or a quiz. A message without items has nothing to
/// show, so its row is hidden instead of rendering an empty one.
struct IrisMessageItem: Hashable, Identifiable {
    enum Content: Hashable {
        case text(String)
        case solutionOffer(IrisSolutionOffer)
        case pointOut(IrisPointOut)
        case quiz(IrisQuiz)
    }

    /// The index of the content block, which is stable even where blocks have no id.
    let id: Int
    let content: Content
}

extension IrisMessageResponseDTO {
    /// What the chat shows for this message, in the order of its content blocks.
    /// A context switch is not an item: it replaces the whole row.
    var displayItems: [IrisMessageItem] {
        content.enumerated().compactMap { index, block in
            itemContent(of: block).map { IrisMessageItem(id: index, content: $0) }
        }
    }

    private func itemContent(of block: IrisMessageContentResponseDTO) -> IrisMessageItem.Content? {
        switch sender {
        case .user:
            return text(of: block).map { .text($0) }
        case .command:
            // A marker only records what Iris did. Anything but a point-out has no representation.
            if case .pointOut(let pointOut)? = block.attributes {
                return .pointOut(pointOut)
            }
            return nil
        case .llm, .artifact, .unknown:
            if let text = text(of: block) {
                return .text(text)
            }
            switch block.attributes {
            case .solutionOffer(let offer)?:
                return .solutionOffer(offer)
            case .quiz(let quiz)?:
                return .quiz(quiz)
            default:
                return nil
            }
        case .ctxswap:
            return nil
        }
    }

    private func text(of block: IrisMessageContentResponseDTO) -> String? {
        guard let text = block.textContent, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}
