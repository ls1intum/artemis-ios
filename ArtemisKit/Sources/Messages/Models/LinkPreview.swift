import Foundation

/// What the server found out about the page of a link. It is a plain payload of `api/communication/link-preview`.
struct LinkPreview: Codable, Equatable, Sendable {
    let title: String?
    let description: String?
    let image: String?
    let url: String?

    /// The page that the card opens.
    var pageURL: URL? {
        url.flatMap(URL.init(string:))
    }

    /// The image of the page, if it has a usable one.
    var imageURL: URL? {
        guard let image, !image.isEmpty else {
            return nil
        }
        return URL(string: image)
    }

    /// A page without a title and a link has nothing to show on a card.
    var isShowable: Bool {
        guard let title, !title.isEmpty else {
            return false
        }
        return pageURL != nil
    }
}
