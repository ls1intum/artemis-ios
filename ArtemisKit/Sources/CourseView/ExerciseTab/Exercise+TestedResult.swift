import Foundation
import SharedModels

/// The result whose tests decide the state of the tasks in the problem statement.
struct TestedResult: Equatable {
    let participationId: Int
    let resultId: Int
}

extension Exercise {
    /// The latest rated result of a build. AI feedback is a result of its own, but it ran no tests.
    var testedResult: TestedResult? {
        guard case .programming(let programming) = self else { return nil }
        var latest: TestedResult?
        var latestCompletionDate = Date.distantPast
        for participation in (programming.studentParticipations ?? []).map(\.baseParticipation) {
            for submission in (participation.submissions ?? []).map(\.baseSubmission) {
                for case let result? in submission.results ?? [] where result.rated == true && result.assessmentType != .automaticAthena {
                    let completionDate = result.completionDate ?? .distantPast
                    guard let resultId = result.id, latest == nil || completionDate >= latestCompletionDate else { continue }
                    latest = TestedResult(participationId: participation.id, resultId: resultId)
                    latestCompletionDate = completionDate
                }
            }
        }
        return latest
    }
}
