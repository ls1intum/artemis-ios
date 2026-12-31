import PDFKit
import SwiftUI

/// SwiftUI has no view that zooms into a vector page, so this wraps PDFKit.
struct DiagramPDFView: UIViewRepresentable {
    let diagram: AssessedDiagram
    let highlights: [DiagramHighlight]
    let onTap: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePage
        view.displaysPageBreaks = false
        view.pageShadowsEnabled = false
        view.backgroundColor = .clear
        view.autoScales = true
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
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

        func show(_ diagram: AssessedDiagram, highlights: [DiagramHighlight], in view: PDFView) {
            let isNewDiagram = diagram !== self.diagram
            guard isNewDiagram || highlights != self.highlights else { return }
            self.diagram = diagram
            self.highlights = highlights
            if isNewDiagram {
                view.document = PDFDocument(data: diagram.pdf)
                view.autoScales = true
                view.maxScaleFactor = 5
            }
            guard let page = view.document?.page(at: 0) else { return }
            page.annotations.forEach(page.removeAnnotation)
            for highlight in highlights {
                guard let region = diagram.regions.first(where: { $0.id == highlight.elementID }) else { continue }
                page.addAnnotation(annotation(for: region, highlight: highlight, pageHeight: diagram.size.height))
            }
        }

        /// PDF pages have their origin at the bottom left corner.
        private func annotation(for region: AssessedDiagram.Region, highlight: DiagramHighlight, pageHeight: Double) -> PDFAnnotation {
            let border = PDFBorder()
            border.lineWidth = highlight.lineWidth
            let annotation: PDFAnnotation
            if let rect = region.rect {
                let bounds = CGRect(x: rect.x, y: pageHeight - rect.y - rect.height, width: rect.width, height: rect.height)
                    .insetBy(dx: -highlight.lineWidth, dy: -highlight.lineWidth)
                annotation = PDFAnnotation(bounds: bounds, forType: .square, withProperties: nil)
            } else {
                let points = (region.points ?? []).map { CGPoint(x: $0.x, y: pageHeight - $0.y) }
                let path = UIBezierPath()
                if let first = points.first { path.move(to: first) }
                points.dropFirst().forEach(path.addLine)
                let bounds = path.bounds.insetBy(dx: -highlight.lineWidth, dy: -highlight.lineWidth)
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
    }
}
