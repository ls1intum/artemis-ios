//
//  ContentLinks.swift
//  ArtemisKit
//

import RswiftResources
import SwiftUI

/// Opens a link from content that does not lead into the app. Web and e-mail links go to the system, see
/// ``ExternalLinkPolicy``; any other link is not opened, and the presentation that handles content links says so.
public struct ExternalLinkOpener {
    let reportUnsupportedLink: @MainActor (URL) -> Void

    @MainActor
    public func open(_ url: URL) -> OpenURLAction.Result {
        guard ExternalLinkPolicy.allowsOpening(url) else {
            reportUnsupportedLink(url)
            return .discarded
        }
        return .systemAction
    }
}

public extension EnvironmentValues {
    /// The opener of the presentation that shows the content. Outside of one that handles content links, a link that
    /// is not opened is only dropped.
    @Entry var externalLinkOpener = ExternalLinkOpener(reportUnsupportedLink: { _ in })
}

public extension View {
    /// Handles the links in the content of a presentation: links into the app open in the app, web and e-mail links go
    /// to the system, and any other link shows that it cannot be opened. Every presentation that shows content with
    /// links handles them itself, because an alert cannot appear from below a sheet or a cover.
    func handlesContentLinks() -> some View {
        modifier(ContentLinksModifier())
    }

    /// Hands every link below this view to the system, also a link to the signed-in server. For screens whose links the
    /// app or the server sets, for example the legal pages of the about screen. A page of the server that the app has no
    /// screen for would otherwise end in the alert that the link is not supported, see ``handlesContentLinks()``.
    func opensLinksInSystem() -> some View {
        environment(\.openURL, OpenURLAction(handler: ExternalLinkOpener.opensInSystem))
    }
}

extension ExternalLinkOpener {
    /// Opens a link that the app or the server sets without asking the app's own screens first. Like content links,
    /// only web and e-mail links leave the app, see ``ExternalLinkPolicy``. Nothing reports a refused link, because
    /// these links are not content that a person wrote.
    @MainActor
    static func opensInSystem(_ url: URL) -> OpenURLAction.Result {
        ExternalLinkOpener(reportUnsupportedLink: { _ in }).open(url)
    }
}

private struct ContentLinksModifier: ViewModifier {
    @State private var unsupportedLink: URL?

    func body(content: Content) -> some View {
        let opener = ExternalLinkOpener { unsupportedLink = $0 }
        content
            .environment(\.externalLinkOpener, opener)
            .environment(\.openURL, OpenURLAction { url in
                if DeeplinkHandler.shared.handle(url: url) {
                    return .handled
                }
                return opener.open(url)
            })
            .alert(R.string.localizable.linkCannotBeOpened(), isPresented: Binding {
                unsupportedLink != nil
            } set: { isShowing in
                if !isShowing {
                    unsupportedLink = nil
                }
            }) {}
    }
}
