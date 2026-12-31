import PDFKit
import SharedModels
import SwiftUI
import XCTest
@testable import CourseView

@MainActor
final class ModelReviewCanvasTests: XCTestCase {
    private let animal = "550e8400-e29b-41d4-a716-446655440001"

    func testTapSelectsTheElementAtThatPosition() async throws {
        let (diagram, view, coordinator) = try await mountedDiagram()
        var selected: [String] = []
        coordinator.onTap = { selected.append($0) }
        for id in ["a1", "m1"] {
            coordinator.tap(at: try center(of: id, in: diagram, view: view), in: view)
        }
        XCTAssertEqual(selected, ["a1", "m1"])
        view.scaleFactor *= 2
        coordinator.tap(at: try center(of: "a1", in: diagram, view: view), in: view)
        XCTAssertEqual(selected.last, "a1", "Zooming must not shift the tapped element")
    }

    func testHighlightsFollowTheElements() async throws {
        let (diagram, view, coordinator) = try await mountedDiagram()
        let edge = try XCTUnwrap(diagram.regions.first { $0.points != nil })
        let highlights = [highlight(animal, positive: true, selected: true), highlight(edge.id, positive: false, selected: false),
                          highlight("missing", positive: nil, selected: false)]
        coordinator.show(diagram, highlights: highlights, in: view)
        let page = try XCTUnwrap(view.document?.page(at: 0))
        XCTAssertEqual(page.annotations.count, 2, "Unknown elements have no outline")
        let rect = try XCTUnwrap(diagram.regions.first { $0.id == animal }?.rect)
        XCTAssertEqual(page.annotations[0].bounds.midX, rect.x + rect.width / 2, accuracy: 0.5)
        XCTAssertEqual(page.annotations[0].bounds.midY, diagram.size.height - rect.y - rect.height / 2, accuracy: 0.5)
        coordinator.show(diagram, highlights: [], in: view)
        XCTAssertTrue(page.annotations.isEmpty)
    }

    func testReferencesWithAndWithoutTypePrefix() {
        XCTAssertEqual(DiagramHighlight.elementID(of: "Class:1234"), "1234")
        XCTAssertEqual(DiagramHighlight.elementID(of: "1234"), "1234")
    }

    func testInvalidModelFails() async {
        do {
            _ = try await AssessedDiagram.render(model: "{}", dark: false)
            XCTFail("An invalid model must not be drawn")
        } catch {}
    }

    func testAppearance() async throws {
        for dark in [false, true] {
            let (diagram, view, coordinator) = try await mountedDiagram(dark: dark)
            let edge = try XCTUnwrap(diagram.regions.first { $0.points != nil })
            coordinator.show(diagram, highlights: [highlight(animal, positive: true, selected: true), highlight("m2", positive: false, selected: false),
                                                   highlight(edge.id, positive: false, selected: false)], in: view)
            view.layoutIfNeeded()
            try await Task.sleep(for: .seconds(1))
            let image = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) }
            let attachment = XCTAttachment(image: image)
            attachment.name = dark ? "diagram-dark" : "diagram-light"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    private func highlight(_ id: String, positive: Bool?, selected: Bool) -> DiagramHighlight {
        DiagramHighlight(elementID: id, reference: "Element:\(id)", isPositive: positive, isSelected: selected)
    }

    private func mountedDiagram(dark: Bool = false) async throws -> (AssessedDiagram, PDFView, DiagramPDFView.Coordinator) {
        let diagram = try await AssessedDiagram.render(model: fixtureModel(), dark: dark)
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 390, height: 460))
        view.displayMode = .singlePage
        view.displaysPageBreaks = false
        let window = try makeTestWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        let coordinator = DiagramPDFView.Coordinator()
        coordinator.show(diagram, highlights: [], in: view)
        view.layoutIfNeeded()
        return (diagram, view, coordinator)
    }

    private func center(of id: String, in diagram: AssessedDiagram, view: PDFView) throws -> CGPoint {
        let rect = try XCTUnwrap(diagram.regions.first { $0.id == id }?.rect)
        let page = try XCTUnwrap(view.document?.page(at: 0))
        return view.convert(CGPoint(x: rect.x + rect.width / 2, y: diagram.size.height - rect.y - rect.height / 2), from: page)
    }

    private func fixtureModel() throws -> String {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let name = "qa-modeling-submissions-with-results"
        let fixture = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/StudentQA") ?? bundle.url(forResource: name, withExtension: "json"))
        let submissions = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [[String: Any]])
        return try XCTUnwrap(submissions.first?["model"] as? String)
    }
}
