import PDFKit
import SwiftUI

/// SwiftUI has no view that zooms into a vector page, so this wraps PDFKit.
struct DiagramPDFView: UIViewRepresentable {
    let diagram: AssessedDiagram
    let highlights: [DiagramHighlight]
    let onTap: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> DiagramPageView {
        let view = DiagramPageView()
        view.displayMode = .singlePage
        view.displaysPageBreaks = false
        view.pageShadowsEnabled = false
        view.backgroundColor = .clear
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.delegate = context.coordinator
        // Without this, a double tap on an element with feedback would open the feedback instead of zooming.
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = context.coordinator
        tap.require(toFail: doubleTap)
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(doubleTap)
        return view
    }

    func updateUIView(_ view: DiagramPageView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.show(diagram, highlights: highlights, in: view)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// The distance in screen points at which a thin line still reacts to a tap.
        private static let touchTolerance = 22.0

        var onTap: (String) -> Void = { _ in }
        private var diagram: AssessedDiagram?
        private var highlights: [DiagramHighlight] = []

        func show(_ diagram: AssessedDiagram, highlights: [DiagramHighlight], in view: DiagramPageView) {
            let isNewDiagram = diagram !== self.diagram
            guard isNewDiagram || highlights != self.highlights else { return }
            let selected = highlights.first(where: \.isSelected)
            let isNewSelection = selected?.elementID != self.highlights.first(where: \.isSelected)?.elementID
            self.diagram = diagram
            self.highlights = highlights
            if isNewDiagram {
                view.document = PDFDocument(data: diagram.pdf)
                view.resetZoom()
            }
            guard let page = view.document?.page(at: 0) else { return }
            page.annotations.forEach(page.removeAnnotation)
            for highlight in highlights {
                guard let region = diagram.regions.first(where: { $0.id == highlight.elementID }) else { continue }
                page.addAnnotation(annotation(for: region, highlight: highlight, pageSize: diagram.size))
                if highlight == selected, isNewSelection { reveal(page.annotations.last, on: page, in: view) }
            }
        }

        /// The selected feedback can belong to an element outside the visible part of an enlarged diagram.
        private func reveal(_ annotation: PDFAnnotation?, on page: PDFPage, in view: DiagramPageView) {
            guard let bounds = annotation?.bounds, view.isZoomed else { return }
            if !view.bounds.intersects(view.convert(bounds, from: page)) {
                view.center(on: CGPoint(x: bounds.midX, y: bounds.midY), of: page)
            }
        }

        /// PDF pages have their origin at the bottom left corner.
        private func annotation(for region: AssessedDiagram.Region, highlight: DiagramHighlight, pageSize: CGSize) -> PDFAnnotation {
            let lineWidth = highlight.lineWidth(pageWidth: pageSize.width)
            let border = PDFBorder()
            border.lineWidth = lineWidth
            let annotation: PDFAnnotation
            if let rect = region.rect {
                let bounds = CGRect(x: rect.x, y: pageSize.height - rect.y - rect.height, width: rect.width, height: rect.height)
                    .insetBy(dx: -lineWidth, dy: -lineWidth)
                annotation = PDFAnnotation(bounds: bounds, forType: .square, withProperties: nil)
            } else {
                let points = (region.points ?? []).map { CGPoint(x: $0.x, y: pageSize.height - $0.y) }
                let path = UIBezierPath()
                if let first = points.first { path.move(to: first) }
                points.dropFirst().forEach(path.addLine)
                let bounds = path.bounds.insetBy(dx: -lineWidth, dy: -lineWidth)
                // The path of an ink annotation is relative to its bounds.
                path.apply(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
                annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
                annotation.add(path)
            }
            annotation.border = border
            annotation.color = highlight.color
            annotation.isReadOnly = true
            return annotation
        }

        @objc
        func tapped(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? PDFView else { return }
            tap(at: recognizer.location(in: view), in: view)
        }

        @objc
        func doubleTapped(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? DiagramPageView else { return }
            view.toggleZoom(at: recognizer.location(in: view))
        }

        func tap(at location: CGPoint, in view: PDFView) {
            guard let diagram, let page = view.document?.page(at: 0) else { return }
            let point = view.convert(location, to: page)
            let tolerance = Self.touchTolerance / max(view.scaleFactor, 0.01)
            if let id = diagram.element(at: CGPoint(x: point.x, y: diagram.size.height - point.y), tolerance: tolerance) {
                onTap(id)
            }
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        /// PDFKit has its own double tap, which would undo the zoom of this one.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            isDoubleTap(recognizer) && isDoubleTap(other)
        }

        private func isDoubleTap(_ recognizer: UIGestureRecognizer) -> Bool {
            (recognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2
        }
    }
}

/// Shows the whole page first, and never enlarges a small diagram on its own.
final class DiagramPageView: PDFView {
    private static let largestScale: CGFloat = 5
    private static let doubleTapZoom: CGFloat = 2.5
    private var fittingScale: CGFloat = 0

    var isZoomed: Bool { scaleFactor > fittingScale * 1.01 }

    /// Enlarges the diagram around a point, or shows the whole diagram again.
    func toggleZoom(at location: CGPoint) {
        guard let page = document?.page(at: 0) else { return }
        guard !isZoomed else {
            scaleFactor = fittingScale
            return
        }
        let center = convert(location, to: page)
        scaleFactor = min(fittingScale * Self.doubleTapZoom, maxScaleFactor)
        self.center(on: center, of: page)
    }

    /// On iOS 27, `go(to:)` shows the whole page again. Scrolling keeps the zoom.
    func center(on point: CGPoint, of page: PDFPage) {
        guard let scrollView = scrollView(in: self) else { return }
        layoutIfNeeded()
        let position = convert(point, from: page)
        let inset = scrollView.adjustedContentInset
        let end = CGPoint(x: scrollView.contentSize.width + inset.right - scrollView.bounds.width,
                          y: scrollView.contentSize.height + inset.bottom - scrollView.bounds.height)
        let offset = scrollView.contentOffset
        scrollView.contentOffset = CGPoint(x: max(-inset.left, min(offset.x + position.x - bounds.midX, end.x)),
                                           y: max(-inset.top, min(offset.y + position.y - bounds.midY, end.y)))
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { self.scrollView(in: $0) }.first
    }

    func resetZoom() {
        fittingScale = 0
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = min(scaleFactorForSizeToFit, 1)
        guard document != nil, scale > 0, scale != fittingScale else { return }
        let keepsZoom = fittingScale > 0 && isZoomed
        fittingScale = scale
        minScaleFactor = scale
        maxScaleFactor = Self.largestScale
        if !keepsZoom || scaleFactor < scale { scaleFactor = scale }
    }
}
