import SwiftUI

/// The share icon in the toolbar of a screen. It is not shown without a link.
public struct WebLinkShareButton: View {
    private let link: SharedWebLink?

    public init(link: SharedWebLink?) {
        self.link = link
    }

    public var body: some View {
        if let link {
            ShareLink(item: link.text, subject: Text(verbatim: link.title ?? "")) {
                Label(.share, systemImage: "square.and.arrow.up")
            }
            .labelStyle(.iconOnly)
        }
    }
}
