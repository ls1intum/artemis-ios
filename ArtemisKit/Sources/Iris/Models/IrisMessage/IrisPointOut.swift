import Foundation

/// Wire format of a `pointOut` `attributes` block of a `COMMAND` message, mirroring
/// the `IrisPointOut` of the web client: `{"type": "pointOut", "parameters": {...}}`.
/// It records that Iris pointed at a slide or a video position of a lecture unit.
/// Like the web client, it requires a lecture unit and a page or a timestamp;
/// the other parameters only label the marker or tell where it leads.
struct IrisPointOut: Decodable, Hashable {
    static let type = "pointOut"

    /// What Iris pointed at. A point-out always names a slide, a video position or both.
    enum Position: Hashable {
        /// The slide to show, counted from the start of the deck.
        case page(Int)
        /// The video position in seconds.
        case timestamp(Double)
        case pageAndTimestamp(page: Int, timestamp: Double)
    }

    let lectureUnitId: Int64
    /// The lecture of the unit. The server adds it to the markers it stores.
    let lectureId: Int?
    let position: Position
    /// The number printed on the slide. A label only, never navigated by.
    let displayPage: Int?
    let lectureUnitName: String?

    private enum CodingKeys: String, CodingKey {
        case parameters
    }

    private enum ParameterKeys: String, CodingKey {
        case lectureUnitId, lectureId, page, displayPage, timestamp, lectureUnitName
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: CodingKeys.self)
        let parameters = try root.nestedContainer(keyedBy: ParameterKeys.self, forKey: .parameters)
        lectureUnitId = try parameters.decode(Int64.self, forKey: .lectureUnitId)
        let page = try parameters.decodeIfPresent(Int.self, forKey: .page)
        let timestamp = try parameters.decodeIfPresent(Double.self, forKey: .timestamp)
        // Only labels and a hint for the navigation: a value of the wrong type is dropped
        // instead of rejecting a point-out that can still be shown.
        lectureId = try? parameters.decodeIfPresent(Int.self, forKey: .lectureId)
        displayPage = try? parameters.decodeIfPresent(Int.self, forKey: .displayPage)
        lectureUnitName = try? parameters.decodeIfPresent(String.self, forKey: .lectureUnitName)

        guard lectureUnitId > 0, page.map({ $0 >= 1 }) ?? true, timestamp.map({ $0.isFinite && $0 >= 0 }) ?? true,
              let position = Position(page: page, timestamp: timestamp) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "A point-out needs a lecture unit and a valid page or timestamp."))
        }
        self.position = position
    }
}

private extension IrisPointOut.Position {
    init?(page: Int?, timestamp: Double?) {
        switch (page, timestamp) {
        case let (page?, timestamp?):
            self = .pageAndTimestamp(page: page, timestamp: timestamp)
        case let (page?, nil):
            self = .page(page)
        case let (nil, timestamp?):
            self = .timestamp(timestamp)
        case (nil, nil):
            return nil
        }
    }
}
