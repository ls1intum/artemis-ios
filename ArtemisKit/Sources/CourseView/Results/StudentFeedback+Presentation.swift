import Foundation
import SharedModels

extension StudentFeedback {
    struct Diagnostic: Decodable {
        let filePath: String?
        let startLine: Int?
        let endLine: Int?
        let rule: String?
        let message: String?
        let priority: String?
    }

    enum Group: CaseIterable { case tests, staticAnalysis, manual, policy }

    var message: String {
        if let diagnostic { return diagnostic.message ?? detailText ?? "" }
        if let standardMessage, !standardMessage.isEmpty {
            return [standardMessage, detailText, text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return detailText?.isEmpty == false ? detailText! : text ?? ""
    }

    var diagnostic: Diagnostic? {
        guard group == .staticAnalysis, let detailText else { return nil }
        return try? JSONDecoder().decode(Diagnostic.self, from: Data(detailText.utf8))
    }

    var title: String {
        if group == .staticAnalysis {
            let category = String((text ?? "").dropFirst("SCAFeedbackIdentifier:".count))
            return [category, diagnostic?.rule].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        if group == .policy { return String((text ?? "").dropFirst("SubPolFeedbackIdentifier:".count)) }
        return testCase?.testName ?? text ?? ""
    }

    var sourceReference: String? {
        if let diagnostic, let file = diagnostic.filePath, let first = diagnostic.startLine, first > 0 {
            let last = max(first, diagnostic.endLine ?? first)
            return "file:\(file)_line:\(first - 1)-\(last - 1)"
        }
        return reference
    }

    var group: Group {
        if staticCodeAnalysis == true || text?.hasPrefix("SCAFeedbackIdentifier:") == true { return .staticAnalysis }
        if text?.hasPrefix("SubPolFeedbackIdentifier:") == true { return .policy }
        return type == "AUTOMATIC" || type == "AUTOMATIC_ADAPTED" ? .tests : .manual
    }
}
