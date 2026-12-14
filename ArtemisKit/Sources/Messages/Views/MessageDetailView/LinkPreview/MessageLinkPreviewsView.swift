import DesignLibrary
import SwiftUI

/// Cards for the web links of a message. A card opens the page of its link.
struct MessageLinkPreviewsView: View {
    let content: String

    @State private var viewModel = MessageLinkPreviewsViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: .s) {
            ForEach(viewModel.previews, id: \.url) { preview in
                // Several cards would be too tall with an image each.
                LinkPreviewCard(preview: preview, showsImage: viewModel.previews.count == 1)
            }
        }
        .task(id: content) {
            await viewModel.load(content: content)
        }
    }
}

private struct LinkPreviewCard: View {
    let preview: LinkPreview
    let showsImage: Bool

    var body: some View {
        if let pageURL = preview.pageURL {
            Link(destination: pageURL) {
                VStack(alignment: .leading, spacing: .s) {
                    if showsImage, let imageURL = preview.imageURL {
                        ArtemisAsyncImage(imageURL: imageURL) {
                            EmptyView()
                        }
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 160)
                        .clipShape(.rect(cornerRadius: .s))
                    }
                    Text(preview.title ?? "")
                        .font(.headline)
                        .lineLimit(2)
                    if let description = preview.description, !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    if let host = pageURL.host() {
                        Text(host)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: .m))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(R.string.localizable.linkPreviewAccessibilityLabel(preview.title ?? ""))
        }
    }
}
