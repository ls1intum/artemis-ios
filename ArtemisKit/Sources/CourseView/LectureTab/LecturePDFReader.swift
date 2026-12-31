import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct LecturePDFReader: View {
    let url: URL
    let explicitPage: Int?
    let progress: LectureMediaProgress?
    var requiresExactPage = false
    @State private var document: PDFDocument?
    @State private var page = 0
    @State private var loaded = false
    @State private var saveFailed = false
    @State private var targetUnavailable = false
    @State private var restorationError = false
    @State private var readerGeneration = UUID()
    @State private var isReadingWithoutBars = false
    @State private var scrollDirection = PDFDisplayDirection.vertical
    @State private var isSavingFile = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    /// Only the pages can bring the bars back, and VoiceOver needs the bars to reach their buttons.
    private var hidesBars: Bool {
        isReadingWithoutBars && document != nil && !restorationError && !voiceOverEnabled
    }

    var body: some View {
        Group {
            if restorationError {
                ContentUnavailableView {
                    Label(.pdfPositionNotRestored, systemImage: "doc.questionmark")
                } description: {
                    Text(.pdfTryAgainOrExport)
                } actions: {
                    Button(.retry) { readerGeneration = UUID(); restorationError = false }
                }
            } else if let document, document.pageCount > 0 {
                VStack(spacing: 0) {
                    LecturePDFView(document: document, page: $page, scrollDirection: scrollDirection,
                                   onTap: { withAnimation { isReadingWithoutBars.toggle() } },
                                   onRestoreFailure: { restorationError = true })
                        .id(readerGeneration)
                    if !hidesBars {
                        Divider()
                        Stepper(value: $page, in: 0...(document.pageCount - 1)) {
                            Text(String(localized: .pdfPageOfCount(page + 1, document.pageCount)))
                                .monospacedDigit()
                        }
                        .padding()
                        .accessibilityLabel(String(localized: .pdfPageLabel))
                        .accessibilityValue(String(localized: .pdfPageValue(page + 1, document.pageCount)))
                    }
                }
            } else if loaded {
                let title = String(localized: targetUnavailable ? .pdfSlideUnavailable : .pdfCouldNotBeOpened)
                let message = String(localized: targetUnavailable ? .pdfSlideUnavailableDescription : .pdfCouldNotBeOpenedDescription)
                ContentUnavailableView(title, systemImage: "doc.questionmark", description: Text(message))
            } else {
                ProgressView(String(localized: .pdfOpening))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: url) { Label(.share, systemImage: "square.and.arrow.up") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu(.moreOptions, systemImage: "ellipsis") {
                    Button(.saveToFiles, systemImage: "folder") { isSavingFile = true }
                    Picker(.pdfScrollDirection, selection: $scrollDirection) {
                        Label(.pdfScrollVertically, systemImage: "arrow.up.and.down").tag(PDFDisplayDirection.vertical)
                        Label(.pdfScrollHorizontally, systemImage: "arrow.left.and.right").tag(PDFDisplayDirection.horizontal)
                    }
                }
            }
        }
        .fileExporter(isPresented: $isSavingFile, document: LecturePDFFile(url: url), contentType: .pdf,
                      defaultFilename: url.deletingPathExtension().lastPathComponent) { result in
            if case .failure = result { saveFailed = true }
        }
        .alert(Text(.saveToFilesFailed), isPresented: $saveFailed) {}
        .toolbarVisibility(hidesBars ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(hidesBars)
        .task {
            guard !loaded else { return }
            document = PDFDocument(url: url)
            if document?.isLocked == true { document = nil }
            let count = document?.pageCount ?? 0
            if requiresExactPage, let explicitPage, LectureMediaSlidePage.documentIndex(page: explicitPage, pageCount: count) == nil {
                targetUnavailable = true
                document = nil
                loaded = true
                return
            }
            page = progress?.pageIndex(explicitPage: explicitPage, pageCount: count)
                ?? min(max(0, (explicitPage ?? 1) <= 1 ? 0 : (explicitPage ?? 1) - 1), max(0, count - 1))
            loaded = true
        }
        .onChange(of: page) { _, value in
            if loaded, document != nil, !restorationError { progress?.save(page: value) }
        }
        .onDisappear {
            if loaded, document != nil, !restorationError { progress?.save(page: page) }
        }
    }
}

struct LecturePDFView: UIViewRepresentable {
    let document: PDFDocument
    @Binding var page: Int
    let scrollDirection: PDFDisplayDirection
    let onTap: () -> Void
    let onRestoreFailure: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> LectureReadingPDFView {
        let view = LectureReadingPDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = scrollDirection
        view.backgroundColor = .systemBackground
        context.coordinator.attach(view)
        view.document = document
        context.coordinator.request(page, in: view)
        return view
    }

    func updateUIView(_ view: LectureReadingPDFView, context: Context) {
        context.coordinator.parent = self
        if view.document !== document {
            context.coordinator.beginRestoration(to: page)
            view.document = document
        }
        if view.displayDirection != scrollDirection {
            // The pages are laid out again, so the reading position is restored as after a rotation.
            context.coordinator.beginRestoration(to: page)
            view.displayDirection = scrollDirection
        }
        context.coordinator.request(page, in: view)
    }

    static func dismantleUIView(_ view: LectureReadingPDFView, coordinator: Coordinator) {
        coordinator.stop()
        view.willLayout = nil; view.didLayout = nil
        view.document = nil
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: LecturePDFView
        private var observer: NSObjectProtocol?
        private weak var readingView: LectureReadingPDFView?
        private var desiredPage: Int
        private var lastSize = CGSize.zero
        private var restoring = true
        private var scheduled = false
        private var active = true
        private var attempts = 0
        private var restorationID = UUID()

        init(_ parent: LecturePDFView) { self.parent = parent; desiredPage = parent.page }

        func attach(_ view: LectureReadingPDFView) {
            readingView = view
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            tap.delegate = self
            view.addGestureRecognizer(tap)
            // A gesture during deferred placement would be discarded by the restore gate.
            view.isUserInteractionEnabled = false
            view.willLayout = { [weak self, weak view] in
                guard let self, let view, self.active, view.bounds.size != self.lastSize else { return }
                // PDFKit can emit page zero while rebuilding its document view.
                // Gate those notifications before calling super.layoutSubviews.
                // Hiding the bars only changes the height, which keeps the pages and the reading position.
                if self.restoring || view.bounds.width != self.lastSize.width {
                    self.beginRestoration(to: self.parent.page)
                }
                self.lastSize = view.bounds.size
            }
            view.didLayout = { [weak self, weak view] in
                if let view { self?.restoreAfterLayout(view) }
            }
            observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self, weak view] _ in
                // The observer is registered for the main queue, so the block runs on the main actor.
                MainActor.assumeIsolated {
                    guard let self, let view, self.active else { return }
                    guard view.bounds.width == self.lastSize.width else {
                        self.beginRestoration(to: self.parent.page)
                        view.setNeedsLayout()
                        return
                    }
                    guard !self.restoring, view.document === self.parent.document,
                          let current = view.currentPage else { return }
                    let index = self.parent.document.index(for: current)
                    guard index != NSNotFound else { return }
                    self.desiredPage = index
                    if self.parent.page != index { self.parent.page = index }
                }
            }
        }

        @objc
        func handleTap() {
            parent.onTap()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            readingView.map { $0.acceptsTap(at: touch.location(in: $0)) } ?? false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        /// A double tap zooms, so it must not hide the bars as well.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            (otherGestureRecognizer as? UITapGestureRecognizer).map { $0.numberOfTapsRequired > 1 } ?? false
        }

        func beginRestoration(to page: Int) {
            desiredPage = page
            readingView?.isUserInteractionEnabled = false
            restoring = true; scheduled = false; attempts = 0
            restorationID = UUID()
        }

        func request(_ page: Int, in view: LectureReadingPDFView) {
            if page != desiredPage { beginRestoration(to: page) }
            if restoring { view.setNeedsLayout() }
        }

        private func restoreAfterLayout(_ view: LectureReadingPDFView) {
            guard active, restoring, !scheduled, view.bounds.width > 0, view.bounds.height > 0 else { return }
            scheduled = true
            let request = restorationID
            Task { @MainActor [weak self, weak view] in
                guard let self, let view, self.active, self.restorationID == request else { return }
                guard view.bounds.size == self.lastSize else { self.scheduled = false; view.setNeedsLayout(); return }
                view.layoutDocumentView()
                guard let target = self.parent.document.page(at: self.desiredPage) else {
                    self.stop(); self.parent.onRestoreFailure(); return
                }
                view.go(to: target)
                // Allow PDFKit's deferred initial/rotation layout to finish before
                // accepting reading notifications or persisting its current page.
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view, self.active, self.restorationID == request else { return }
                    self.scheduled = false
                    if let current = view.currentPage, self.parent.document.index(for: current) == self.desiredPage {
                        self.restoring = false
                        view.isUserInteractionEnabled = true
                    } else {
                        self.attempts += 1
                        if self.attempts < 5 { view.setNeedsLayout(); view.layoutIfNeeded() } else { self.stop(); self.parent.onRestoreFailure() }
                    }
                }
            }
        }

        func stop() {
            readingView?.isUserInteractionEnabled = false
            active = false; restorationID = UUID(); scheduled = false
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
        }
        isolated deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
