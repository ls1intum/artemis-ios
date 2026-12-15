import Foundation
import RswiftResources
import SharedModels

extension StudentFeedback.Group {
    var title: String {
        switch self {
        case .tests: R.string.localizable.reviewTests()
        case .staticAnalysis: R.string.localizable.reviewStaticAnalysis()
        case .manual: R.string.localizable.reviewComments()
        case .policy: R.string.localizable.reviewPolicy()
        }
    }
}

extension ReviewAssessmentState {
    var title: String {
        switch self {
        case .assessed: R.string.localizable.reviewAssessed()
        case .preliminary: R.string.localizable.reviewPreliminary()
        case .feedbackPending: R.string.localizable.reviewFeedbackPending()
        case .feedbackFailed: R.string.localizable.reviewFeedbackFailed()
        case .feedbackTimedOut: R.string.localizable.reviewFeedbackTimedOut()
        }
    }
}

extension ReviewError {
    /// The message for any failure of a review request.
    static func message(for error: Error) -> String {
        switch error {
        case ReviewError.denied: R.string.localizable.reviewDenied()
        case ReviewError.identity: R.string.localizable.reviewIdentityError()
        case ReviewError.http(404): R.string.localizable.reviewNotFound()
        default: R.string.localizable.reviewLoadError()
        }
    }
}
