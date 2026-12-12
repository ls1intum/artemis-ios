import Foundation
import SharedModels

extension ReviewParticipation {
    func assessedSubmission(submissionID: Int, resultID: Int) throws -> ReviewSubmission {
        guard let submission = submissions?.first(where: { $0.id == submissionID }),
              submission.results?.contains(where: { $0?.id == resultID }) == true else { throw ReviewError.identity }
        return submission
    }

    func references(courseID: Int, exerciseID: Int) -> [ReviewReference] {
        guard let id else { return [] }
        return (submissions ?? []).flatMap { submission -> [ReviewReference] in
            guard let sid = submission.id else { return [] }
            return (submission.results ?? []).compactMap { result in
                guard let result, let rid = result.id else { return nil }
                return ReviewReference(courseID: courseID, exerciseID: exerciseID, participationID: id, submissionID: sid,
                                       resultID: rid, submissionDate: submission.submissionDate, completionDate: result.completionDate, rated: result.rated)
            }
        }.sorted { ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast) }
    }
}
