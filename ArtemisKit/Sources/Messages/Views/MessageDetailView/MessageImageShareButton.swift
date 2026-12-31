import Navigation
import SharedModels
import SwiftUI

/// The share icon of an image in a message.
struct MessageImageShareButton: View {
    let image: UIImage
    let origin: ShareOrigin

    var body: some View {
        GuardedShareButton(item: Image(uiImage: image), origin: origin) { image in
            ShareLink(item: image, preview: SharePreview(String(localized: .sharedImage), image: image)) {
                Label(.share, systemImage: "square.and.arrow.up")
            }
        }
    }
}

extension Conversation {
    /// Shares an image of a message out of its preview.
    var imageShareControl: @MainActor @Sendable (UIImage, URL?) -> AnyView {
        { image, url in
            AnyView(MessageImageShareButton(image: image, origin: url.map(shareOrigin(of:)) ?? shareOrigin))
        }
    }
}
