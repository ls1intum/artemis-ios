import Foundation
import SharedModels

extension Exercise {
    /// The due date that applies to the student, who can have an individual one, for example after an extension.
    /// Without a due date of the exercise there is no individual one either.
    var studentDueDate: Date? {
        guard let dueDate = baseExercise.dueDate else { return nil }
        return getSpecificStudentParticipation(testRun: false)?.individualDueDate ?? dueDate
    }
}
