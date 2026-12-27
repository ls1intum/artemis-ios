import Common
import SwiftUI
import SwiftyBeaver
import UserStore
import WebKit

/// Shows the rendered problem statement of an exercise and reports the height of its content, so that the page can sit
/// inside the scroll view of the exercise instead of scrolling on its own.
struct ProblemStatementWebView: View {
    @Environment(\.openURL) private var openURL
    let html: String
    @Binding var contentHeight: CGFloat
    @Binding var isLoading: Bool
    @State private var content = ProblemStatementPage()

    var body: some View {
        WebView(content.page)
            .webViewContentBackground(.hidden)
            .scrollDisabled(true)
            .webViewMagnificationGestures(.disabled)
            .webViewLinkPreviews(.disabled)
            .task(id: html) {
                content.onLink = { openURL($0) }
                isLoading = true
                await content.show(html: html, baseURL: UserSessionFactory.shared.institution?.baseURL)
                isLoading = false
            }
            .onChange(of: content.height, initial: true) {
                contentHeight = content.height
            }
    }
}

@MainActor
@Observable
final class ProblemStatementPage {
    let page: WebPage
    private(set) var height: CGFloat = .zero
    /// Opens a link that the student tapped, because the page itself never leaves the problem statement.
    @ObservationIgnored var onLink: (URL) -> Void = { _ in }

    private static let sizeMessage = "problemStatementSize"
    private static let reportSize = """
    new ResizeObserver(() => {
        window.webkit.messageHandlers.\(sizeMessage).postMessage(document.body.scrollHeight);
    }).observe(document.body);
    """

    /// Only wide tables scroll. The server's style lets them grow beyond the page, and the page itself has to leave every
    /// other movement to the scroll view of the exercise, also where its content is a little higher than reported.
    private static let scrollOnlyTables = """
    const style = document.createElement('style');
    style.textContent = 'html { overflow: hidden; } table { display: block; max-width: 100%; overflow-x: auto; }';
    document.head.appendChild(style);
    """

    /// What `WebPage.load(html:)` uses when it gets no base URL.
    private static let blankPage = "about:blank"

    private let navigation = OwnDocumentNavigation()

    init() {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        let handler = SizeHandler()
        configuration.userContentController.add(handler, name: Self.sizeMessage)
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.reportSize, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.scrollOnlyTables, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        page = WebPage(configuration: configuration, navigationDecider: navigation)
        page.isInspectable = false
        handler.onHeight = { [weak self] height in self?.height = height }
        navigation.onLink = { [weak self] url in self?.onLink(url) }
    }

    /// Loads the document. Without a base URL the page gets an opaque origin (`about:blank`), never a file URL.
    func show(html: String, baseURL: URL?) async {
        navigation.document = baseURL ?? URL(string: Self.blankPage)
        let load = navigation.gate.expectOwnLoad(url: baseURL?.absoluteString ?? Self.blankPage)
        defer { navigation.gate.finishOwnLoad(load) }
        do {
            if let baseURL {
                for try await _ in page.load(html: html, baseURL: baseURL) {}
            } else {
                for try await _ in page.load(html: html) {}
            }
        } catch {
            // The page stays blank, the rest of the exercise remains usable.
            log.error(error)
        }
    }

    /// The problem statement is HTML that the server renders from text that instructors write. It may not take over the
    /// web view by redirecting it or by opening a window, so only the first main-frame navigation after
    /// `show(html:baseURL:)` started a load is allowed. A redirect during that load is the second one and is cancelled.
    @MainActor
    private final class OwnDocumentNavigation: WebPage.NavigationDeciding {
        var gate = NavigationGate()
        /// The address the problem statement is loaded for.
        var document: URL?
        var onLink: ((URL) -> Void)?

        func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated, let url = action.request.url {
                if !NavigationGate.isSection(url, of: document) {
                    onLink?(url)
                }
                return .cancel
            }
            return gate.decide(targetIsMainFrame: action.target?.isMainFrame, url: action.request.url?.absoluteString, isProgrammatic: action.navigationType == .other)
        }
    }

    struct NavigationGate {
        private var generation = 0
        private var expectedURL: String?

        /// Allows one main-frame navigation, the one that loads the document for `url`. The returned token identifies the load,
        /// because a newer load can start before an older one ends.
        mutating func expectOwnLoad(url: String) -> Int {
            generation += 1
            expectedURL = url
            return generation
        }

        mutating func finishOwnLoad(_ load: Int) {
            if load == generation {
                expectedURL = nil
            }
        }

        /// `targetIsMainFrame` is nil when the navigation would open a new window. A main-frame navigation to another URL or
        /// of another type (link, form) is cancelled without using up the permission, so a script of the previous document
        /// that fires while the new load starts can at most make that load fail, never replace it.
        mutating func decide(targetIsMainFrame: Bool?, url: String?, isProgrammatic: Bool) -> WKNavigationActionPolicy {
            guard let targetIsMainFrame else { return .cancel }
            guard targetIsMainFrame else { return .allow }
            guard isProgrammatic, let expectedURL, Self.withoutTrailingSlash(url) == Self.withoutTrailingSlash(expectedURL) else { return .cancel }
            self.expectedURL = nil
            return .allow
        }

        /// Whether `url` only leads to another place in `document`.
        static func isSection(_ url: URL, of document: URL?) -> Bool {
            guard url.fragment() != nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return false }
            components.fragment = nil
            return withoutTrailingSlash(components.string) == withoutTrailingSlash(document?.absoluteString)
        }

        /// WebKit reports `https://host` as `https://host/` for the load of a document.
        private static func withoutTrailingSlash(_ url: String?) -> String? {
            guard let url, url.hasSuffix("/") else { return url }
            return String(url.dropLast())
        }
    }

    private final class SizeHandler: NSObject, WKScriptMessageHandler {
        var onHeight: ((CGFloat) -> Void)?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let height = message.body as? Double else { return }
            Task { @MainActor in onHeight?(height) }
        }
    }
}
