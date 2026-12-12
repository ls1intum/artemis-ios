import Common
import SwiftUI
import UserStore
import WebKit

/// Shows the rendered problem statement of an exercise and reports the height of its content, so that the page can sit
/// inside the scroll view of the exercise instead of scrolling on its own.
struct ProblemStatementWebView: View {
    let html: String
    @Binding var contentHeight: CGFloat
    @Binding var isLoading: Bool
    @State private var content = ProblemStatementPage()

    var body: some View {
        WebView(content.page)
            .webViewContentBackground(.hidden)
            .scrollDisabled(true)
            .task(id: html) {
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

    private static let sizeMessage = "problemStatementSize"
    private static let reportSize = """
    new ResizeObserver(() => {
        window.webkit.messageHandlers.\(sizeMessage).postMessage(document.body.scrollHeight);
    }).observe(document.body);
    """

    private let navigation = OwnDocumentNavigation()

    init() {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        let handler = SizeHandler()
        configuration.userContentController.add(handler, name: Self.sizeMessage)
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.reportSize, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        page = WebPage(configuration: configuration, navigationDecider: navigation)
        page.isInspectable = false
        handler.onHeight = { [weak self] height in self?.height = height }
    }

    /// Loads the document. Without a base URL the page gets an opaque origin (`about:blank`), never a file URL.
    func show(html: String, baseURL: URL?) async {
        let load = navigation.gate.expectOwnLoad()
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

        func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
            gate.decide(targetIsMainFrame: action.target?.isMainFrame)
        }
    }

    struct NavigationGate {
        private var generation = 0
        private var ownLoadPending = false

        /// Allows one main-frame navigation. The returned token identifies the load, because a newer load can start before an older one ends.
        mutating func expectOwnLoad() -> Int {
            generation += 1
            ownLoadPending = true
            return generation
        }

        mutating func finishOwnLoad(_ load: Int) {
            if load == generation {
                ownLoadPending = false
            }
        }

        /// `targetIsMainFrame` is nil when the navigation would open a new window.
        mutating func decide(targetIsMainFrame: Bool?) -> WKNavigationActionPolicy {
            guard let targetIsMainFrame else { return .cancel }
            guard targetIsMainFrame else { return .allow }
            defer { ownLoadPending = false }
            return ownLoadPending ? .allow : .cancel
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
