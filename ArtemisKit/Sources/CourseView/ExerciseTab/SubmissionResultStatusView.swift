//
//  SubmissionResultStatusView.swift
//
//
//  Created by Sven Andabaka on 20.03.23.
//

import Common
import DesignLibrary
import SwiftUI
import SharedModels

struct SubmissionResultStatusView: View {

    enum TextLength {
        case full, short
    }

    private static let noStatus = "–"

    @RefreshedWithParent var exercise: Exercise

    var length: TextLength = .full

    var isUninitialized: Bool {
        switch exercise {
        case .quiz(let quiz):
            return quiz.isUninitialized
        default:
            return (exercise.baseExercise.dueDate ?? .tomorrow) > .now
            && studentParticipation == nil
        }
    }

    var quizNotStarted: Bool {
        switch exercise {
        case .quiz(let quiz):
            return quiz.notStarted || isWaitingForQuizStart
        default:
            return false
        }
    }

    var studentParticipation: StudentParticipation? {
        exercise.getSpecificStudentParticipation(testRun: false)
    }

    var exerciseMissedDeadline: Bool {
        return (exercise.baseExercise.dueDate ?? .tomorrow) < .now
        && studentParticipation == nil
    }

    var notSubmitted: Bool {
        switch exercise {
        case .quiz:
            return false
        default:
            let afterDueDate = (exercise.studentDueDate ?? .distantFuture) < .now
            let hasParticipation = studentParticipation != nil
            let hasNoSubmissions = studentParticipation?.submissions?.isEmpty ?? true

            return afterDueDate && hasParticipation && hasNoSubmissions && !isFinishedBySubmitting
        }
    }

    /// The overview of the exercises can omit the submissions. Except for programming exercises, only submitting finishes a
    /// participation.
    private var isFinishedBySubmitting: Bool {
        if case .programming = exercise {
            return false
        }
        return studentParticipation?.initializationState == .finished
    }

    /// The participation of a quiz is only finished when the quiz ends, not when the student submits.
    private var hasSubmittedRunningQuiz: Bool {
        guard case .quiz = exercise, studentParticipation?.initializationState == .initialized else {
            return false
        }
        return studentParticipation?.submissions?.contains { $0.baseSubmission.submitted == true } ?? false
    }

    /// Opening a quiz creates the participation, also when the quiz has not been started yet.
    private var isWaitingForQuizStart: Bool {
        guard case .quiz(let quiz) = exercise,
              quiz.quizEnded != true,
              studentParticipation?.initializationState == .initialized,
              let batches = quiz.quizBatches, !batches.isEmpty else {
            return false
        }
        return batches.allSatisfy { $0.started == false }
    }

    var text: [String] {
        var result: [String] = []
        if exercise.baseExercise.teamMode ?? false,
           exercise.baseExercise.studentAssignedTeamIdComputed ?? false,
           exercise.baseExercise.studentAssignedTeamId == nil {
            result.append(length == .full
                          ? String(localized: .userNotAssignedToTeam)
                          : String(localized: .userNotAssignedToTeamShort))
        }
        if isUninitialized {
            result.append( length == .full
                           ? String(localized: .userNotStartedExercise)
                           : String(localized: .notYetStarted))
        }
        if exerciseMissedDeadline {
            result.append(length == .full
                          ? String(localized: .exerciseMissedDeadline)
                          : String(localized: .exerciseMissedDeadlineShort))
        }
        if notSubmitted {
            result.append(length == .full
                          ? String(localized: .exerciseNotSubmitted)
                          : Self.noStatus)
        }
        if studentParticipation?.initializationState == .finished || hasSubmittedRunningQuiz {
            result.append(length == .full
                          ? String(localized: .userSubmitted)
                          : String(localized: .userSubmittedShort))
        }
        if studentParticipation?.initializationState == .initialized,
           case .quiz = exercise,
           !hasSubmittedRunningQuiz,
           !isWaitingForQuizStart {
            result.append(length == .full
                          ? String(localized: .userParticipating)
                          : String(localized: .userParticipatingShort))
        }
        if quizNotStarted {
            // The list of exercises does not say whether the quiz waits for its start or for the student.
            result.append(String(localized: .notYetStarted))
        }
        if result.isEmpty {
            if case .programming = exercise {
                result.append(String(localized: .noGradedResult))
            } else {
                result.append(Self.noStatus)
            }
        }
        return length == .full ? result : (result.first.map { [$0] } ?? [])
    }

    var result: Result? {
        let submissionResults: [Result] = studentParticipation?.submissions?
            .flatMap { submission in
                (submission.baseSubmission.results ?? []).compactMap { $0 }.map { result in
                    // The server sends the result inside its submission, which knows whether the build failed.
                    var result = result
                    result.submission = result.submission ?? submission
                    return result
                }
            }
            .filter { $0.rated == true } ?? []

        let latestFromSubmissions = submissionResults
            .max(by: { ($0.completionDate ?? .distantPast) < ($1.completionDate ?? .distantPast) })

        return latestFromSubmissions
    }

    var body: some View {
        if let result, let participation = studentParticipation {
            SubmissionResultView(exercise: exercise,
                                 participation: participation,
                                 result: result,
                                 missingResultInfo: .noInformation,
                                 isBuilding: false,
                                 short: true)
        } else {
            VStack(alignment: .leading) {
                ForEach(text, id: \.self) { line in
                    Text(line)
                        .foregroundColor(Color.Artemis.secondaryLabel)
                }
            }
        }
    }
}
