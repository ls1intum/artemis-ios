import PDFKit

/// The pages of a lecture PDF. They always fill at least the width of the view.
final class LectureReadingPDFView: PDFView {
    var willLayout: (() -> Void)?
    var didLayout: (() -> Void)?

    override func layoutSubviews() {
        willLayout?()
        super.layoutSubviews()
        limitZoomToPageWidth()
        didLayout?()
    }

    /// Has to be asked when the touch begins, because PDFKit then follows the link or clears the selection.
    func acceptsTap(at point: CGPoint) -> Bool {
        guard currentSelection == nil else { return false }
        if let page = page(for: point, nearest: false),
           let annotation = page.annotation(at: convert(point, to: page)),
           annotation.url != nil || annotation.action != nil || annotation.destination != nil {
            return false
        }
        return true
    }

    /// The zoom at which a page fills the width. PDFKit only fits the height of pages next to each other, so that a page
    /// can be wider than the screen. There, this is the zoom at which the whole page is visible.
    private var pageWidthZoom: CGFloat {
        let zoom = scaleFactorForSizeToFit
        guard displayDirection == .horizontal, let page = document?.page(at: 0) else { return zoom }
        let pageSize = page.bounds(for: displayBox).size
        let width = page.rotation.isMultiple(of: 180) ? pageSize.width : pageSize.height
        let margins = pageBreakMargins.left + pageBreakMargins.right
        guard width > 0 else { return zoom }
        return min(zoom, bounds.width / (width + margins))
    }

    /// The width changes with a rotation. Pages that filled the old width fill the new one, others keep their zoom.
    private func limitZoomToPageWidth() {
        let pageWidth = pageWidthZoom
        guard pageWidth > 0, abs(pageWidth - minScaleFactor) > 0.001 else { return }
        let filledWidth = autoScales || scaleFactor <= minScaleFactor + 0.001
        minScaleFactor = pageWidth
        if filledWidth || scaleFactor < pageWidth {
            scaleFactor = pageWidth
        }
    }
}
