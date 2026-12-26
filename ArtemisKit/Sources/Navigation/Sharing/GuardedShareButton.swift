import SwiftUI

/// Where a shared image or file comes from, which decides what the user has to confirm first.
public enum ShareOrigin: Sendable {
    case publicConversation
    /// A private channel, a group chat or a direct message.
    case privateConversation
    /// A file of a lecture, which is usually protected by copyright.
    case courseMaterial
}

/// The share icon of an image or a file. It opens the share sheet at once or after the question that `origin` needs.
public struct GuardedShareButton<Item, Link: View>: View {
    private let item: Item
    private let origin: ShareOrigin
    private let shareLink: (Item) -> Link

    @State private var question = PrivateShareQuestion<Item>()
    @State private var isWarningPresented = false

    /// - Parameter shareLink: The `ShareLink` for the item.
    public init(item: Item, origin: ShareOrigin, @ViewBuilder shareLink: @escaping (Item) -> Link) {
        self.item = item
        self.origin = origin
        self.shareLink = shareLink
    }

    public var body: some View {
        switch origin {
        case .publicConversation:
            shareLink(item)
        case .privateConversation:
            Button(.share, systemImage: "square.and.arrow.up") {
                question.ask(for: item)
            }
            .privateShareQuestion($question, shareLink: shareLink)
        case .courseMaterial:
            Button(.share, systemImage: "square.and.arrow.up") {
                isWarningPresented = true
            }
            .sheet(isPresented: $isWarningPresented) {
                CopyrightWarning {
                    shareLink(item)
                }
            }
        }
    }
}

public extension GuardedShareButton where Item == URL, Link == ShareLink<CollectionOfOne<URL>, Never, Never, Label<Text, Image>> {
    /// Shares the file at `file`, which has to be on the device.
    init(file: URL, origin: ShareOrigin) {
        self.init(item: file, origin: origin) { file in
            ShareLink(item: file) {
                Label(.share, systemImage: "square.and.arrow.up")
            }
        }
    }
}

/// Warns that a file is protected by copyright. It can only be shared once the user confirms to have the permission.
struct CopyrightWarning<Link: View>: View {
    @Environment(\.dismiss) private var dismiss
    @State private var hasPermission = false
    @ViewBuilder let shareLink: Link

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label {
                        Text(.copyrightWarningMessage)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                    }
                }
                Section {
                    Toggle(.copyrightPermission, isOn: $hasPermission)
                    shareLink
                        .disabled(!hasPermission)
                        // A form does not dim the label of a disabled share link.
                        .foregroundStyle(hasPermission ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                        .tint(hasPermission ? nil : Color(.tertiaryLabel))
                }
            }
            .navigationTitle(.copyrightWarningTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
