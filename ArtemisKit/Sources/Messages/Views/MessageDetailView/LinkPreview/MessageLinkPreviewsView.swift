import DesignLibrary
import RswiftResources
import SwiftUI

/// Cards for the web links of a message. A card opens the page of its link.
struct MessageLinkPreviewsView: View {
    let content: String

    @State private var viewModel = MessageLinkPreviewsViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: .s) {
            ForEach(viewModel.cards) { card in
                // Several cards would be too tall with an image each.
                LinkPreviewCard(card: card, showsImage: viewModel.cards.count == 1)
            }
        }
        .task(id: content) {
            await viewModel.load(content: content)
        }
    }
}

private struct LinkPreviewCard: View {
    let card: MessageLinkCard
    let showsImage: Bool

    private var preview: LinkPreview {
        card.preview
    }

    var body: some View {
        // The link of the message is opened and its host is shown, because the page decides what its preview says.
        Link(destination: card.link) {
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
                if let host = card.link.host() {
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
