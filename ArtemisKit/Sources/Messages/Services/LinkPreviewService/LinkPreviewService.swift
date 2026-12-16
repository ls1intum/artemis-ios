import Common
import Foundation

protocol LinkPreviewService: Sendable {
    /// Asks the server what the page of the link looks like. Answers that are done are remembered, so a message that
    /// scrolls in again does not ask again.
    func linkPreview(for url: URL) async -> DataState<LinkPreview>
}

enum LinkPreviewServiceFactory {
    static let shared: LinkPreviewService = LinkPreviewServiceImpl()
}
