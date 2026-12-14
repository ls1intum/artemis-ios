import SwiftUI

/// The preview cards below the text of a message.
@MainActor
@Observable
final class MessageLinkPreviewsViewModel {
    private(set) var previews = [LinkPreview]()

    private let service: LinkPreviewService

    init(service: LinkPreviewService = LinkPreviewServiceFactory.shared) {
        self.service = service
    }

    /// Loads the previews of the links of `content`. A link without a usable preview has no card.
    func load(content: String) async {
        let urls = MessageLinks.previewableURLs(in: content)
        guard !urls.isEmpty else {
            previews = []
            return
        }
        let loaded = await withTaskGroup(of: (Int, LinkPreview?).self) { group in
            for (index, url) in urls.enumerated() {
                group.addTask { [service] in
                    (index, await service.linkPreview(for: url).value)
                }
            }
            var results = [(Int, LinkPreview?)]()
            for await result in group {
                results.append(result)
            }
            return results
        }
        // The message changed while the previews were loading. The task of the new content owns the state.
        guard !Task.isCancelled else {
            return
        }
        previews = loaded
            .sorted { $0.0 < $1.0 }
            .compactMap(\.1)
            .filter(\.isShowable)
    }
}
