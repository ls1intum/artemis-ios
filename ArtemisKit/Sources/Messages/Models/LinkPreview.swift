import Foundation

/// What the server found out about the page of a link. It is a plain payload of `api/communication/link-preview`.
/// The server answers with text from a page that anyone can write, so nothing in it decides where a card leads.
struct LinkPreview: Codable, Equatable, Sendable {
    let title: String?
    let description: String?
    let image: String?
    let url: String?

    /// The image of the page, if it has a usable one. Only secure addresses are loaded.
    var imageURL: URL? {
        guard let image, let url = URL(string: image), url.scheme?.lowercased() == "https" else {
            return nil
        }
        return url
    }

    /// A page without a title has nothing to show on a card.
    var isShowable: Bool {
        guard let title else {
            return false
        }
        return !title.isEmpty
    }
}

/// A card: the link of the message and what the server found out about it. The card opens the link of the message,
/// never an address that the server answered.
struct MessageLinkCard: Equatable, Identifiable, Sendable {
    let link: URL
    let preview: LinkPreview

    var id: URL {
        link
    }
}
