import Navigation
import PDFKit
import SwiftUI
import UIKit
import XCTest
@testable import CourseView

@MainActor
final class LecturePDFLayoutTests: XCTestCase {
    func testActualPDFViewKeepsReadingPageAcrossUnmountReopenAndRotation() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let progress = LectureMediaProgress(account: "pdf-layout", server: URL(string: "https://example.org")!, identity: UUID().uuidString)
        let (host, window) = try mount(LecturePDFReader(url: url, explicitPage: nil, progress: progress))
        defer { window.isHidden = true; window.rootViewController = nil }
        let first = try await pdf(in: host)
        first.go(to: try XCTUnwrap(first.document?.page(at: 2)))
        for _ in 0..<100 where progress.pageIndex(explicitPage: nil, pageCount: 8) != 2 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(progress.pageIndex(explicitPage: nil, pageCount: 8), 2)
        host.rootView = AnyView(EmptyView())
        host.view.layoutIfNeeded()
        for _ in 0..<200 where findPDF(in: host.view) != nil {
            host.view.setNeedsLayout(); host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(findPDF(in: host.view), "The previous reader must be unmounted before reopening")
        host.rootView = AnyView(LecturePDFReader(url: url, explicitPage: nil, progress: progress))
        let reopened = try await pdf(in: host)
        XCTAssertEqual(index(reopened), 2)
        window.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
        host.view.frame = window.bounds
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        reopened.setNeedsLayout(); reopened.layoutIfNeeded()
        let rotated = try await pdf(in: host)
        XCTAssertEqual(index(rotated), 2)
        XCTAssertGreaterThan(rotated.bounds.width, rotated.bounds.height)
        XCTAssertEqual(progress.pageIndex(explicitPage: nil, pageCount: 8), 2)
    }

    func testExplicitPageIsAppliedToNativePDFViewAfterLayout() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let progress = LectureMediaProgress(account: "pdf-target", server: URL(string: "https://example.org")!, identity: UUID().uuidString)
        progress.save(page: 7)
        let (host, window) = try mount(LecturePDFReader(url: url, explicitPage: 3, progress: progress))
        defer { window.isHidden = true; window.rootViewController = nil }
        let view = try await pdf(in: host)
        XCTAssertEqual(index(view), 2)
        XCTAssertEqual(progress.pageIndex(explicitPage: nil, pageCount: 8), 2)
    }

    func testNativePDFDoesNotAcceptInputUntilInitialPlacementIsVerified() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let progress = LectureMediaProgress(account: "pdf-ready", server: URL(string: "https://example.org")!, identity: UUID().uuidString)
        let reader = LecturePDFReader(url: url, explicitPage: 3, progress: progress)
        let (host, window) = try mount(reader.frame(width: 390, height: 0))
        defer { window.isHidden = true; window.rootViewController = nil }
        for _ in 0..<200 where findPDF(in: host.view)?.document?.pageCount != 8 {
            host.view.setNeedsLayout(); host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
        let initial = try XCTUnwrap(findPDF(in: host.view))
        XCTAssertEqual(initial.bounds.height, 0, accuracy: 0.5)
        XCTAssertFalse(initial.isUserInteractionEnabled, "Gestures cannot be accepted while initial positioning would discard them")
        host.rootView = AnyView(reader.frame(width: 390, height: 844))
        let ready = try await pdf(in: host)
        XCTAssertEqual(index(ready), 2)
    }

    func testPagesCannotBecomeNarrowerThanTheView() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let (host, window) = try mount(LecturePDFReader(url: url, explicitPage: nil, progress: nil))
        defer { window.isHidden = true; window.rootViewController = nil }
        let view = try await pdf(in: host)
        XCTAssertEqual(view.minScaleFactor, view.scaleFactorForSizeToFit, accuracy: 0.001)
        XCTAssertEqual(view.scaleFactor, view.scaleFactorForSizeToFit, accuracy: 0.001)
        XCTAssertGreaterThan(view.maxScaleFactor, view.minScaleFactor)
    }

    func testAWholePageIsVisibleAfterAChangeToHorizontalScrolling() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let document = try XCTUnwrap(PDFDocument(url: url))
        func reader(_ direction: PDFDisplayDirection) -> AnyView {
            AnyView(LecturePDFView(document: document, page: .constant(2), scrollDirection: direction, onTap: {}, onRestoreFailure: {}))
        }
        let (host, window) = try mount(reader(.vertical))
        defer { window.isHidden = true; window.rootViewController = nil }
        let vertical = try await pdf(in: host)
        let verticalZoom = vertical.scaleFactor

        host.rootView = reader(.horizontal)
        host.view.layoutIfNeeded()
        let horizontal = try await pdf(in: host)
        XCTAssertEqual(horizontal.displayDirection, .horizontal)
        XCTAssertEqual(index(horizontal), 2)
        let page = try XCTUnwrap(document.page(at: 2)).bounds(for: horizontal.displayBox)
        XCTAssertLessThanOrEqual(page.width * horizontal.scaleFactor, horizontal.bounds.width)
        XCTAssertLessThanOrEqual(page.height * horizontal.scaleFactor, horizontal.bounds.height)

        host.rootView = reader(.vertical)
        host.view.layoutIfNeeded()
        let again = try await pdf(in: host)
        XCTAssertEqual(index(again), 2)
        XCTAssertEqual(again.scaleFactor, verticalZoom, accuracy: 0.001)
    }

    func testPagesFillTheWidthAgainAfterARotation() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let (host, window) = try mount(LecturePDFReader(url: url, explicitPage: nil, progress: nil))
        defer { window.isHidden = true; window.rootViewController = nil }
        let portrait = try await pdf(in: host)
        // A pinch that ends at the smallest zoom turns the automatic zoom off.
        portrait.scaleFactor = portrait.scaleFactorForSizeToFit
        for size in [CGSize(width: 844, height: 390), CGSize(width: 390, height: 844)] {
            resize(host, window, to: size)
            let view = try await pdf(in: host)
            // An iPhone Duo keeps the pages away from one side.
            let insets = window.safeAreaInsets
            XCTAssertEqual(view.bounds.width, size.width - insets.left - insets.right, accuracy: 0.5)
            XCTAssertEqual(view.minScaleFactor, view.scaleFactorForSizeToFit, accuracy: 0.001)
            XCTAssertEqual(view.scaleFactor, view.scaleFactorForSizeToFit, accuracy: 0.001)
        }
    }

    func testTapHidesTheBarsAndKeepsTheReadingPosition() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let (host, window) = try mount(NavigationStack { LecturePDFReader(url: url, explicitPage: 3, progress: nil) })
        defer { window.isHidden = true; window.rootViewController = nil }
        let view = try await pdf(in: host)
        let scrollView = try XCTUnwrap(findScrollView(in: view))
        scrollView.contentOffset.y += 150
        let height = view.bounds.height
        let top = try XCTUnwrap(view.currentDestination)

        try tap(view)
        try await waitUntil(host) { view.bounds.height > height + 50 }
        XCTAssertGreaterThan(view.bounds.height, height + 50)
        _ = try await pdf(in: host)
        let topWithoutBars = try XCTUnwrap(view.currentDestination)
        XCTAssertEqual(topWithoutBars.page, top.page)
        XCTAssertEqual(topWithoutBars.point.y, top.point.y, accuracy: 120 / view.scaleFactor)

        try tap(view)
        try await waitUntil(host) { abs(view.bounds.height - height) < 1 }
        XCTAssertEqual(view.bounds.height, height, accuracy: 1)
    }

    func testTapHidesTheNavigationBarOfAPushedPage() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let stack = LectureMediaStack(paths: .constant([LectureMediaPath(courseId: 1, lectureId: 1)])) { _ in
            LecturePDFReader(url: url, explicitPage: nil, progress: nil)
        }
        let (host, window) = try mount(stack)
        defer { window.isHidden = true; window.rootViewController = nil }
        let mounted = try await pdf(in: host)
        let view = try XCTUnwrap(mounted as? LectureReadingPDFView)
        let navigation = try XCTUnwrap(findNavigationController(in: host))
        try await waitUntil(host) { !navigation.isNavigationBarHidden }
        XCTAssertFalse(navigation.isNavigationBarHidden)

        try tap(view)
        try await waitUntil(host) { navigation.isNavigationBarHidden }
        XCTAssertTrue(navigation.isNavigationBarHidden)

        try tap(view)
        try await waitUntil(host) { !navigation.isNavigationBarHidden }
        XCTAssertFalse(navigation.isNavigationBarHidden)
    }

    func testPushedPageWithoutSlidesShowsTheNavigationBar() async throws {
        let stack = LectureMediaStack(paths: .constant([LectureMediaPath(courseId: 1, lectureId: 1)])) { _ in Text(verbatim: "Video") }
        let (host, window) = try mount(stack)
        defer { window.isHidden = true; window.rootViewController = nil }
        try await waitUntil(host) { self.findNavigationController(in: host)?.viewControllers.count == 2 }
        let navigation = try XCTUnwrap(findNavigationController(in: host))
        XCTAssertEqual(navigation.viewControllers.count, 2)
        try await waitUntil(host) { !navigation.isNavigationBarHidden }
        XCTAssertFalse(navigation.isNavigationBarHidden)
    }

    func testTapOnALinkDoesNotHideTheBars() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let (host, window) = try mount(LecturePDFReader(url: url, explicitPage: nil, progress: nil))
        defer { window.isHidden = true; window.rootViewController = nil }
        let mounted = try await pdf(in: host)
        let view = try XCTUnwrap(mounted as? LectureReadingPDFView)
        let page = try XCTUnwrap(view.document?.page(at: 0))
        let link = PDFAnnotation(bounds: CGRect(x: 100, y: 600, width: 200, height: 100), forType: .link, withProperties: nil)
        link.url = URL(string: "https://example.org")
        page.addAnnotation(link)
        let recognizer = try tapRecognizer(of: view)
        let onLink = TouchStub(point: view.convert(CGPoint(x: 200, y: 650), from: page))
        let besideLink = TouchStub(point: view.convert(CGPoint(x: 400, y: 650), from: page))
        XCTAssertEqual(recognizer.delegate?.gestureRecognizer?(recognizer, shouldReceive: onLink), false)
        XCTAssertEqual(recognizer.delegate?.gestureRecognizer?(recognizer, shouldReceive: besideLink), true)
    }

    private func resize(_ host: UIHostingController<AnyView>, _ window: UIWindow, to size: CGSize) {
        window.frame = CGRect(origin: .zero, size: size)
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
    }

    private func waitUntil(_ host: UIHostingController<AnyView>, _ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func tapRecognizer(of view: PDFView) throws -> UITapGestureRecognizer {
        let recognizers = (view.gestureRecognizers ?? []).compactMap { $0 as? UITapGestureRecognizer }
        return try XCTUnwrap(recognizers.first { $0.delegate is LecturePDFView.Coordinator })
    }

    private func tap(_ view: PDFView) throws {
        let coordinator = try XCTUnwrap(tapRecognizer(of: view).delegate as? LecturePDFView.Coordinator)
        coordinator.handleTap()
    }

    private func findNavigationController(in controller: UIViewController) -> UINavigationController? {
        if let navigation = controller as? UINavigationController { return navigation }
        return controller.children.lazy.compactMap { self.findNavigationController(in: $0) }.first
    }

    private func findScrollView(in view: UIView) -> UIScrollView? {
        if let scrollView = view as? UIScrollView { return scrollView }
        return view.subviews.lazy.compactMap { self.findScrollView(in: $0) }.first
    }

    private func index(_ view: PDFView) -> Int? { view.currentPage.flatMap { view.document?.index(for: $0) } }
    private func mount(_ reader: some View) throws -> (UIHostingController<AnyView>, UIWindow) {
        let host = UIHostingController(rootView: AnyView(reader))
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host; window.makeKeyAndVisible()
        host.view.frame = window.bounds; host.view.layoutIfNeeded()
        return (host, window)
    }
    private func pdf(in host: UIHostingController<AnyView>) async throws -> PDFView {
        for _ in 0..<200 {
            host.view.setNeedsLayout(); host.view.layoutIfNeeded()
            if let view = findPDF(in: host.view), view.document?.pageCount == 8, view.bounds.width > 0, view.bounds.height > 0, view.isUserInteractionEnabled { return view }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("PDF must finish layout and enable input before navigation")
        throw NSError(domain: "LecturePDFLayoutTests", code: 1)
    }
    private func findPDF(in view: UIView) -> PDFView? {
        if let pdf = view as? PDFView { return pdf }
        return view.subviews.lazy.compactMap { self.findPDF(in: $0) }.first
    }
    private func makePDF() throws -> URL {
        let document = PDFDocument()
        for index in 0..<8 {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 612, height: 792)).image { context in
                UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 612, height: 792))
                ("Scanned page \(index + 1)" as NSString).draw(at: CGPoint(x: 40, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 30), .foregroundColor: UIColor.black])
            }
            document.insert(try XCTUnwrap(PDFPage(image: image)), at: index)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("pdf")
        try XCTUnwrap(document.dataRepresentation()).write(to: url)
        return url
    }
}

private final class TouchStub: UITouch {
    private let point: CGPoint

    init(point: CGPoint) {
        self.point = point
        super.init()
    }

    override func location(in view: UIView?) -> CGPoint { point }
}
