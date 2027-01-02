import Foundation
import SharedModels

extension StudentFeedback.Group {
    var title: String {
        switch self {
        case .tests: String(localized: .reviewTests)
        case .staticAnalysis: String(localized: .reviewStaticAnalysis)
        case .manual: String(localized: .reviewComments)
        case .policy: String(localized: .reviewPolicy)
        }
    }
}

extension ReviewAssessmentState {
    var title: String {
        switch self {
        case .assessed: String(localized: .reviewAssessed)
        case .preliminary: String(localized: .reviewPreliminary)
        case .feedbackPending: String(localized: .reviewFeedbackPending)
        case .feedbackFailed: String(localized: .reviewFeedbackFailed)
        case .feedbackTimedOut: String(localized: .reviewFeedbackTimedOut)
        }
    }
}

extension ReviewError {
    /// The message for any failure of a review request.
    static func message(for error: Error) -> String {
        switch error {
        case ReviewError.denied: String(localized: .reviewDenied)
        case ReviewError.identity: String(localized: .reviewIdentityError)
        case ReviewError.notText: String(localized: .reviewNotText)
        case ReviewError.http(404): String(localized: .reviewNotFound)
        default: String(localized: .reviewLoadError)
        }
    }
}
