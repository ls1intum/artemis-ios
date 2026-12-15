import Foundation
import SharedModels

/// The assessed submission, its result and the released feedback of one review.
struct ReviewDocument {
    let reference: ReviewReference
    let exercise: ReviewExercise
    let submission: ReviewSubmission
    let result: ReviewResult
    var feedback: [StudentFeedback]
    var quiz: DTO.StudentQuizParticipation?
    var practice: Bool?

    private var participation: ReviewParticipation? {
        exercise.studentParticipations?.first(where: { $0.id == reference.participationID })
    }

    var isLate: Bool? {
        ReviewDeadline.isLate(submitted: submission.submissionDate, due: exercise.dueDate, individual: participation?.individualDueDate)
    }

    var assessmentState: ReviewAssessmentState {
        let practice = self.practice ?? (participation?.testRun == true)
        return .resolve(.init(exerciseType: exercise.type, exerciseAssessment: exercise.assessmentType, resultAssessment: result.assessmentType,
                              completion: result.completionDate, successful: result.successful, practice: practice,
                              assessmentDue: exercise.assessmentDueDate, rebuild: exercise.buildAndTestStudentSubmissionsAfterDueDate), now: .now)
    }

    var preliminary: Bool { assessmentState == .preliminary }
}
