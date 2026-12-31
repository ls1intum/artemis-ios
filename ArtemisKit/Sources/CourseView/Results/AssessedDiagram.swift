import ApollonRenderer
import CoreGraphics
import Foundation

/// A model drawn by the Apollon renderer, with the position of each element on the page.
///
/// The renderer's object is immutable and safe for concurrent use, so it can be created in the background.
final class AssessedDiagram: @unchecked Sendable {
    struct Region: Decodable, Identifiable {
        struct Rect: Decodable {
            let x: Double
            let y: Double
            let width: Double
            let height: Double
        }

        struct Point: Decodable {
            let x: Double
            let y: Double
        }

        let id: String
        let label: String?
        let rect: Rect?
        let points: [Point]?
    }

    enum RenderError: Error {
        case incompleteDrawing
        /// The student submitted a diagram without any element.
        case noElements
    }

    let pdf: Data
    let size: CGSize
    let regions: [Region]
    private let diagram: ApollonDiagram

    private init(model: String, dark: Bool) throws {
        guard !Self.isEmpty(model) else { throw RenderError.noElements }
        var error: NSError?
        guard let diagram = ApollonRender(Data(model.utf8), dark, &error) else {
            throw error ?? RenderError.incompleteDrawing
        }
        guard let pdf = diagram.pdf(), let regions = diagram.regions() else {
            throw RenderError.incompleteDrawing
        }
        self.diagram = diagram
        self.pdf = pdf
        self.size = CGSize(width: diagram.width(), height: diagram.height())
        self.regions = try JSONDecoder().decode([Region].self, from: regions)
    }

    @concurrent
    static func render(model: String, dark: Bool) async throws -> AssessedDiagram {
        try AssessedDiagram(model: model, dark: dark)
    }

    /// Feedback refers to an element by its ID, usually with the element type in front: `Class:1234`.
    func region(for reference: String) -> Region? {
        if let region = regions.first(where: { $0.id == reference }) { return region }
        guard let separator = reference.firstIndex(of: ":") else { return nil }
        let id = reference[reference.index(after: separator)...]
        return regions.first { $0.id == id }
    }

    /// Models before version 4 call the nodes elements, and version 3 stores them by their ID.
    private static func isEmpty(_ model: String) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: Data(model.utf8)) as? [String: Any],
              let nodes = json["nodes"] ?? json["elements"] else { return false }
        return (nodes as? [Any])?.isEmpty ?? (nodes as? [String: Any])?.isEmpty ?? false
    }

    /// The element at a point whose origin is the top left corner of the page.
    func element(at point: CGPoint, tolerance: Double) -> String? {
        let id = diagram.element(at: point.x, y: point.y, tolerance: tolerance)
        return id.isEmpty ? nil : id
    }
}
