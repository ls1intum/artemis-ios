import Navigation

extension IrisPointOut {
    /// The slide of the deck, if Iris pointed at one.
    var page: Int? {
        switch position {
        case .page(let page), .pageAndTimestamp(let page, _):
            page
        case .timestamp:
            nil
        }
    }

    /// What the marker names. The page is the number printed on the slide, which is what
    /// the student reads off it and what Iris names in its answer. Slides without a
    /// printed number are named by their place in the deck.
    var labelledPosition: Position {
        switch position {
        case .page(let page):
            .page(displayPage ?? page)
        case let .pageAndTimestamp(page, timestamp):
            .pageAndTimestamp(page: displayPage ?? page, timestamp: timestamp)
        case .timestamp:
            position
        }
    }

    /// The slide of the unit as the lecture view opens it. A video position cannot be
    /// opened yet, so a point-out without a page opens the unit.
    var mediaTarget: LectureMediaTarget {
        LectureMediaTarget(unitId: lectureUnitId, originalSlideNumber: page)
    }
}
