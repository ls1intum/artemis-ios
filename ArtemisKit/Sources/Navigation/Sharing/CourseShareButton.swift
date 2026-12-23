import SwiftUI

public extension EnvironmentValues {
    /// The link of the open course, which the toolbars of its tabs share.
    @Entry var courseWebLink: SharedWebLink?
}

/// The share icon of the open course, next to the notifications in the toolbars of its tabs.
public struct CourseShareButton: View {
    @Environment(\.courseWebLink) private var link

    private let placement: BackToRootButton.Placement
    private let sizeClass: UserInterfaceSizeClass?

    public init(placement: BackToRootButton.Placement, sizeClass: UserInterfaceSizeClass?) {
        self.placement = placement
        self.sizeClass = sizeClass
    }

    public var body: some View {
        // As for the other course buttons, an iPad with regular width has a separate bar.
        if placement != .navBar || sizeClass == .compact || UIDevice.current.userInterfaceIdiom != .pad {
            WebLinkShareButton(link: link)
        }
    }
}
