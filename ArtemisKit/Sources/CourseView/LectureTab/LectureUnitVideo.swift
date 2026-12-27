import AVKit
import DesignLibrary
import Extensions
import SharedModels
import SwiftUI
import UserStore
import WebKit

struct LectureVideoContent: View {
    let unit: AttachmentVideoUnit
    let videoSource: URL
    /// The address that the instructor entered, which the browser can open.
    let page: URL
    let streamDidFail: @MainActor () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var playback: LectureVideoPlayback
    @State private var providerPlayback = LectureProviderPlayback()
    private let snapshot: LectureMediaSession?
    @State private var sessionValid: Bool

    init(unit: AttachmentVideoUnit, videoSource: URL, page: URL, identity: String,
         snapshot: LectureMediaSession?, streamDidFail: @escaping @MainActor () -> Void) {
        self.unit = unit
        self.videoSource = videoSource
        self.page = page
        self.snapshot = snapshot
        self.streamDidFail = streamDidFail
        _sessionValid = State(initialValue: snapshot?.isCurrent == true)
        _playback = State(initialValue: LectureVideoPlayback(source: videoSource, identity: identity, snapshot: snapshot))
    }

    var body: some View {
        Group {
            if !sessionValid {
                ContentUnavailableView(LectureMediaError.sessionChanged.localizedDescription, systemImage: "person.crop.circle.badge.exclamationmark")
            } else if LectureMediaSource.classify(videoSource) == .video {
                ZStack {
                    Color.black
                    if let player = playback.player { LectureVideoPlayer(player: player, playback: playback) }
                    switch playback.state {
                    case .loading:
                        ProgressView(String(localized: .videoLoading))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.background)
                    case .failed(let message):
                        ContentUnavailableView {
                            Label(.videoCouldNotBePlayed, systemImage: "video.slash")
                        } description: {
                            Text(message)
                        } actions: {
                            Button(.retry) { Task { await playback.load() } }
                        }
                        .background(.background)
                    case .ready: EmptyView()
                    }
                }
            } else {
                LectureProviderContent(url: videoSource, active: scenePhase == .active, playback: providerPlayback)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let description = unit.description, !description.isEmpty {
                    NavigationLink {
                        ScrollView {
                            Text(description)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                        .navigationTitle(.aboutVideo)
                    } label: {
                        Label(.aboutVideo, systemImage: "info.circle")
                    }
                }
                if sessionValid {
                    Link(destination: page) { Label(.openInBrowser, systemImage: "safari") }
                }
            }
        }
        .task {
            if LectureMediaSource.classify(videoSource) == .video { await playback.prepareIfNeeded() }
        }
        .onChange(of: playback.state) { previous, state in
            if case .failed = state, previous == .loading, snapshot?.isCurrent == true { streamDidFail() }
        }
        .onAppear { playback.viewDidAppear() }
        .onDisappear { playback.viewDidDisappear(); providerPlayback.pause() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { playback.pause(); providerPlayback.pause() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in playback.pause(); providerPlayback.pause() }
        .onUserSessionChange {
            playback.sessionChanged()
            sessionValid = snapshot?.isCurrent == true
        }
    }
}

struct LectureVideoPlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    let playback: LectureVideoPlayback

    func makeCoordinator() -> Coordinator { Coordinator(playback) }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = LectureAVPlayerController()
        controller.player = player
        controller.videoGravity = .resizeAspect
        controller.entersFullScreenWhenPlaybackBegins = true
        controller.exitsFullScreenWhenPlaybackEnds = false
        controller.allowsPictureInPicturePlayback = false
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.delegate = context.coordinator
        controller.continuityDelegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        // AVKit can temporarily cover/reparent the inline SwiftUI hierarchy.
        // The model releases its item on actual viewer departure, not fullscreen.
        guard !coordinator.playback.fullScreenPresented else { return }
        // Retiring an inline controller must not pause the model’s shared player.
        // Another controller may already be displaying it after fullscreen ends.
        controller.player = nil
        controller.delegate = nil
        (controller as? LectureAVPlayerController)?.continuityDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, @MainActor AVPlayerViewControllerDelegate {
        let playback: LectureVideoPlayback
        init(_ playback: LectureVideoPlayback) { self.playback = playback }

        func playerViewController(_ controller: AVPlayerViewController,
                                  willBeginFullScreenPresentationWithAnimationCoordinator transition: any UIViewControllerTransitionCoordinator) {
            playback.beginFullScreenPresentation()
            transition.animate(alongsideTransition: nil) { [weak self, weak controller] context in
                guard context.isCancelled, let self else { return }
                self.playback.endFullScreenPresentation(inlineAttached: controller?.viewIfLoaded?.window != nil)
            }
        }

        func playerViewController(_ controller: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator transition: any UIViewControllerTransitionCoordinator) {
            let exit = playback.beginFullScreenExit()
            let completed = transition.animate(alongsideTransition: nil) { [weak self, weak controller] context in
                self?.playback.completeFullScreenExit(exit, cancelled: context.isCancelled,
                                                      inlineAttached: controller?.viewIfLoaded?.window != nil)
            }
            if !completed {
                playback.completeFullScreenExit(exit, cancelled: transition.isCancelled,
                                                inlineAttached: controller.viewIfLoaded?.window != nil)
            }
        }
    }
}

private final class LectureAVPlayerController: AVPlayerViewController {
    // AVPlayerViewController.delegate is weak; retain its continuity bridge for
    // the duration of AVKit's fullscreen ownership, even if SwiftUI is covered.
    var continuityDelegate: LectureVideoPlayer.Coordinator?
}

/// A separate, ephemeral website store never receives Artemis cookies. The fixed
/// viewport remains usable even when a provider blocks embedding or requires login.
private struct LectureProviderContent: View {
    let url: URL
    let active: Bool
    let playback: LectureProviderPlayback
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = UUID()

    var body: some View {
        ZStack {
            LectureProviderPlayer(url: url, active: active, playback: playback, loading: $loading, failed: $failed).id(attempt)
            if loading { ProgressView(String(localized: .providerLoading)) }
            if failed {
                VStack(spacing: 12) {
                    Label(.providerCouldNotBeOpened, systemImage: "network.slash").font(.headline)
                    Text(.providerTryAgain)
                        .font(.callout).multilineTextAlignment(.center)
                    Button(.retry) { loading = true; failed = false; attempt = UUID() }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
            }
        }
    }
}

private struct LectureProviderPlayer: UIViewRepresentable {
    let url: URL
    let active: Bool
    let playback: LectureProviderPlayback
    @Binding var loading: Bool
    @Binding var failed: Bool
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        playback.attach(view)
        view.isOpaque = false
        view.load(URLRequest(url: url))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        if !active { view.pauseAllMediaPlayback() }
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.parent.playback.detach(view)
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
    }
    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: LectureProviderPlayer
        init(_ parent: LectureProviderPlayer) { self.parent = parent }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { parent.loading = false }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.loading = false; parent.failed = true
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.loading = false; parent.failed = true
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { parent.loading = false; parent.failed = true }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, LectureMediaSource.classify(url) != .invalid else { decisionHandler(.cancel); return }
            if action.targetFrame == nil { webView.load(action.request); decisionHandler(.cancel) } else { decisionHandler(.allow) }
        }
    }
}

@MainActor
final class LectureProviderPlayback {
    private weak var webView: WKWebView?
    func attach(_ view: WKWebView) {
        if webView !== view { webView?.pauseAllMediaPlayback() }
        webView = view
    }
    func pause() { webView?.pauseAllMediaPlayback() }
    func detach(_ view: WKWebView) {
        view.pauseAllMediaPlayback()
        if webView === view { webView = nil }
    }
}
