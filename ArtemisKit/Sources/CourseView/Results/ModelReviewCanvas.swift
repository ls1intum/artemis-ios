import RswiftResources
import SharedModels
import SwiftUI
import WebKit

/// Shows a submitted model in the bundled read-only viewer.
struct ModelReviewCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    let model: String
    let diagramType: String?
    let feedback: [StudentFeedback]
    let selectedReference: String?
    let onSelect: (String) -> Void
    @State private var canvas = ModelReviewCanvasModel()

    private var input: ModelReviewInput {
        ModelReviewInput(model: model,
                         diagramType: diagramType ?? "ClassDiagram",
                         feedback: feedback.map(ModelReviewInput.Feedback.init),
                         selectedReference: selectedReference,
                         darkMode: colorScheme == .dark)
    }

    var body: some View {
        Group {
            if canvas.failed {
                ContentUnavailableView(R.string.localizable.reviewModelUnavailable(), systemImage: "square.3.layers.3d")
            } else {
                WebView(canvas.page)
                    .accessibilityLabel(R.string.localizable.reviewAssessedDiagram())
            }
        }
        .task {
            await canvas.recoverFromTerminations()
        }
        .task(id: input) {
            canvas.onSelect = onSelect
            await canvas.render(input)
        }
    }
}

/// Everything the viewer needs to draw the model and to highlight the selected feedback.
private struct ModelReviewInput: Hashable {
    struct Feedback: Hashable {
        let detailText: String
        let reference: String?
        let credits: Double?
        let positive: Bool?

        init(_ feedback: StudentFeedback) {
            detailText = feedback.message
            reference = feedback.reference
            credits = feedback.credits
            positive = feedback.positive
        }

        var json: [String: Any] {
            var json: [String: Any] = ["detailText": detailText]
            json["reference"] = reference
            json["credits"] = credits
            json["positive"] = positive
            return json
        }
    }

    let model: String
    let diagramType: String
    let feedback: [Feedback]
    let selectedReference: String?
    let darkMode: Bool

    func encoded() throws -> String {
        let payload: [String: Any] = [
            "model": try JSONSerialization.jsonObject(with: Data(model.utf8)),
            "diagramType": diagramType,
            "feedback": feedback.map(\.json),
            "selectedReference": selectedReference as Any? ?? NSNull(),
            "darkMode": darkMode
        ]
        return try JSONSerialization.data(withJSONObject: payload, options: .sortedKeys).base64EncodedString()
    }
}

@MainActor
@Observable
private final class ModelReviewCanvasModel {
    private enum Message: String, CaseIterable {
        case ready = "modelReady"
        case error = "modelError"
        case selection = "modelSelection"
    }

    let page: WebPage
    private(set) var failed = false
    @ObservationIgnored var onSelect: (String) -> Void = { _ in }
    private var isReady = false
    private var pending: ModelReviewInput?
    private var rendered: String?
    private let viewer: URL?
    private static let maxRecoveries = 3

    init() {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        let handler = MessageHandler()
        for message in Message.allCases {
            configuration.userContentController.add(handler, name: message.rawValue)
        }
        let viewer = Bundle.module.url(forResource: "index", withExtension: "html", subdirectory: "ModelReview")
        self.viewer = viewer
        page = WebPage(configuration: configuration,
                       navigationDecider: ViewerNavigationDecider(directory: viewer?.deletingLastPathComponent()))
        page.isInspectable = false
        handler.onMessage = { [weak self] name, body in self?.receive(name, body: body) }
        if let viewer {
            page.load(URLRequest(url: viewer))
        } else {
            failed = true
        }
    }

    /// The system ends the web content process under memory pressure. The page is blank afterwards, so it is loaded and drawn again.
    func recoverFromTerminations() async {
        var recoveries = 0
        while !Task.isCancelled, !failed {
            do {
                for try await _ in page.navigations {}
                return
            } catch WebPage.NavigationError.webContentProcessTerminated {
                recoveries += 1
                guard recoveries <= Self.maxRecoveries else {
                    failed = true
                    return
                }
                isReady = false
                rendered = nil
                if let viewer { page.load(URLRequest(url: viewer)) }
            } catch {
                return
            }
        }
    }

    func render(_ input: ModelReviewInput) async {
        pending = input
        guard isReady, !failed else { return }
        do {
            let payload = try input.encoded()
            guard payload != rendered else { return }
            rendered = payload
            let result = try await page.callJavaScript("return window.ArtemisModelReview.renderBase64(payload)",
                                                       arguments: ["payload": payload])
            if (result as? [String: Any])?["ok"] as? Bool == false {
                failed = true
            }
        } catch {
            // A newer input cancels this task. Its result is not an error of the viewer.
            if Task.isCancelled {
                rendered = nil
            } else {
                failed = true
            }
        }
    }

    private func receive(_ name: String, body: Any) {
        switch Message(rawValue: name) {
        case .ready:
            isReady = true
            if let pending {
                Task { await render(pending) }
            }
        case .error:
            failed = true
        case .selection:
            if let reference = (body as? [String: Any])?["reference"] as? String {
                onSelect(reference)
            }
        case nil:
            break
        }
    }

    private final class MessageHandler: NSObject, WKScriptMessageHandler {
        var onMessage: ((String, Any) -> Void)?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame else { return }
            onMessage?(message.name, message.body)
        }
    }

    /// The viewer is a local page. It never navigates to the web.
    private struct ViewerNavigationDecider: WebPage.NavigationDeciding {
        let directory: URL?

        func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
            guard let url = action.request.url, url.isFileURL, let directory,
                  url.standardizedFileURL.path.hasPrefix(directory.standardizedFileURL.path + "/") else { return .cancel }
            return .allow
        }
    }
}
