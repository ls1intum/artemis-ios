import Foundation
import SharedModels

extension ReviewTextAnchor {
    static func range(start: Int, end: Int, in text: String) -> NSRange? {
        guard start >= 0, end > start, end <= text.utf16.count else { return nil }
        let range = NSRange(location: start, length: end - start)
        let units = Array(text.utf16)
        func splitsSurrogate(_ offset: Int) -> Bool {
            offset > 0 && offset < units.count && (0xDC00...0xDFFF).contains(units[offset]) && (0xD800...0xDBFF).contains(units[offset - 1])
        }
        guard !splitsSurrogate(start), !splitsSurrogate(end) else { return nil }
        return range
    }

    static func resolve(reference: String?, blocks: [Self], text: String) -> NSRange? {
        guard let reference else { return nil }
        if let block = blocks.first(where: { $0.id == reference }), let start = block.startIndex, let end = block.endIndex {
            return range(start: start, end: end, in: text)
        }
        if let start = Int(reference), start >= 0, start < text.utf16.count {
            for length in 1...min(8, text.utf16.count - start) {
                if let range = range(start: start, end: start + length, in: text) { return range }
            }
        }
        return nil
    }
}
