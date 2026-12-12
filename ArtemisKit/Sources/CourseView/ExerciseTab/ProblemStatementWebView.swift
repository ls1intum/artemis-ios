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

    init() {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        let handler = SizeHandler()
        configuration.userContentController.add(handler, name: Self.sizeMessage)
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.reportSize, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        page = WebPage(configuration: configuration)
        page.isInspectable = false
        handler.onHeight = { [weak self] height in self?.height = height }
    }

    func show(html: String, baseURL: URL?) async {
        do {
            for try await _ in page.load(html: html, baseURL: baseURL ?? URL(filePath: "/")) {}
        } catch {
            // The page stays blank, the rest of the exercise remains usable.
            log.error(error)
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
