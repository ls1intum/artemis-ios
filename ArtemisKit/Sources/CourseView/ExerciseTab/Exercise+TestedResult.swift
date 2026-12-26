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
        let results = (programming.studentParticipations ?? []).map(\.baseParticipation).flatMap { participation in
            (participation.submissions ?? [])
                .flatMap { $0.baseSubmission.results ?? [] }
                .compactMap { $0 }
                .filter { $0.rated == true && $0.assessmentType != .automaticAthena }
                .map { (participationId: participation.id, result: $0) }
        }
        let latest = results.max { ($0.result.completionDate ?? .distantPast) < ($1.result.completionDate ?? .distantPast) }
        guard let latest, let resultId = latest.result.id else { return nil }
        return TestedResult(participationId: latest.participationId, resultId: resultId)
    }
}
