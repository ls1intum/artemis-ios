//
//  SubmissionResultView.swift
//  
//
//  Created by Sven Andabaka on 21.03.23.
//

import Common
import DesignLibrary
import SwiftUI
import SharedModels

private let maxValueProgrammingResultInts = 255

struct SubmissionResultView: View {
    @Environment(\.resultScorePrecision) private var inheritedPrecision

    let exercise: Exercise
    let participation: BaseParticipation
    let result: Result?
    let missingResultInfo: MissingResultInformation
    let isBuilding: Bool
    var showUngradedResult = false
    var short = false
    var scorePrecision: Int?

    var presentationState: ReviewAssessmentState {
        guard let result else { return .assessed }
        let type: String
        let rebuild: Date?
        if case .programming(let programming) = exercise { type = "programming"; rebuild = programming.buildAndTestStudentSubmissionsAfterDueDate } else { type = "other"; rebuild = nil }
        return .resolve(.init(exerciseType: type, exerciseAssessment: exercise.baseExercise.assessmentType?.rawValue, resultAssessment: result.assessmentType?.rawValue,
                              completion: result.completionDate, successful: result.successful, practice: (participation as? any StudentParticipation)?.testRun == true,
                              assessmentDue: exercise.baseExercise.assessmentDueDate, rebuild: rebuild), now: .now)
    }

    var templateStatus: ResultTemplateStatus {
        guard let result else { return .noResult }

        if result.rated == true {
            return .hasResult
        }

        return result.getTemplateStatus(for: exercise,
                                        and: participation,
                                        isBuilding: isBuilding,
                                        missingResultInfo: missingResultInfo)
    }

    var text: String {
        if [.feedbackPending, .feedbackFailed, .feedbackTimedOut].contains(presentationState) { return presentationState.title }
        switch templateStatus {
        case .isBuilding:
            return String(localized: .building)
        case .missing:
            return String(localized: .programmingFailedSubmissionMesage)
        case .lateNoFeedback:
            return String(localized: .exerciseLateSubmission)
        case .submitted:
            return String(localized: .exerciseSubmitted)
        case .submittedWaitingForGrading:
            return String(localized: .exerciseSubmittedWaitingForGrading)
        case .late:
            if let score {
                return "\(score) \(String(localized: .exerciseLateFeedback))"
            }
            return String(localized: .exerciseLateFeedback)
        case .hasResult:
            return "\(score ?? "") (\(result?.completionDate?.relative ?? ""))"
        default:
            return showUngradedResult ? String(localized: .noResult) : String(localized: .noGradedResult)
        }
    }

    var score: String? {
        guard let result, let resultScore = result.score else {
            return nil
        }

        let precision = scorePrecision ?? inheritedPrecision
        let relativeScore = ReviewScore.rounded(resultScore, precision: precision).clean
        let points = ReviewScore.points(score: resultScore, maximum: exercise.baseExercise.maxPoints, precision: precision)?.clean ?? "—"
        switch exercise {
        case .programming:
            var resultString = ""
            if short {
                if result.testCaseCount ?? 0 > 0 {
                    resultString = String(localized: .short(relativeScore))
                } else {
                    resultString = String(localized: .programmingShort(relativeScore, buildAndTestMessage ?? ""))
                }
            } else if result.codeIssueCount ?? 0 > 0 {
                resultString = String(localized: .programmingCodeIssues(
                    relativeScore,
                    buildAndTestMessage ?? "",
                    result.codeIssueCount ?? 0 >= maxValueProgrammingResultInts ? "\(maxValueProgrammingResultInts)+" : "\(result.codeIssueCount ?? 0)",
                    points))
            } else {
                resultString = String(localized: .programming(
                    relativeScore,
                    buildAndTestMessage ?? "",
                    points))
            }

            if presentationState == .preliminary {
                resultString += " (\(String(localized: .preliminary)))"
            }

            return resultString
        default:
            return short ? String(localized: .short(relativeScore)) :
                String(localized: .nonProgramming(relativeScore, points))
        }
    }

    var buildAndTestMessage: String? {
        guard let result else {
            return nil
        }

        switch result.submission {
        case .programming(let submission):
            if submission.buildFailed ?? false {
                return String(localized: .buildFailed)
            }
            if (result.testCaseCount ?? 0) < 1 {
                if result.assessmentType == .manual || result.assessmentType == .semiAutomatic {
                    return String(localized: .manualResult)
                }
                return String(localized: .buildSuccessfulNoTests)
            }
            return String(localized: .buildSuccessfulTests(
                result.passedTestCaseCount ?? 0 >= maxValueProgrammingResultInts ? "\(maxValueProgrammingResultInts)+" : "\(result.passedTestCaseCount ?? 0)",
                result.testCaseCount ?? 0 >= maxValueProgrammingResultInts ? "\(maxValueProgrammingResultInts)+" : "\(result.testCaseCount ?? 0)"))
        default:
            return nil
        }
    }

    var body: some View {
        HStack {
            if let icon = templateStatus.getIcon(for: result, assessmentState: presentationState) {
                icon
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: .extraSmallImage)
            }
            Text(text)
        }.foregroundColor(templateStatus.getColor(for: result, assessmentState: presentationState))
    }
}

extension ResultTemplateStatus {

    func getIconName(result: Result?, assessmentState: ReviewAssessmentState?) -> String? {
        if let override = assessmentState?.badgeIconName { return override }
        switch self {
        case .isBuilding:
            return "circle-notch-solid"
        case .hasResult, .late:
            guard let result else {
                return "circle-question-solid"
            }
            if result.isBuildFailedAndResultIsAutomatic {
                return "circle-xmark-solid"
            }
            if assessmentState == .preliminary || (assessmentState == nil && result.isResultPreliminary) {
                // Finished AI feedback never counts towards the score, but nothing about it is open.
                return result.assessmentType == .automaticAthena ? "circle-check-solid" : "circle-question-solid"
            }
            if result.isOnlyCompilationTested(for: self) {
                return "circle-check-solid"
            }
            if result.score == nil {
                return result.successful ?? false ? "circle-check-solid" : "circle-xmark-solid"
            }
            if result.score! >= MIN_SCORE_GREEN {
                return "circle-check-solid"
            }
            return "circle-xmark-solid"
        case .submitted, .submittedWaitingForGrading, .lateNoFeedback:
            return nil
        case .missing:
            return "circle-exclamation-solid"
        default:
            return "circle-solid"
        }
    }

    func getIcon(for result: Result?, assessmentState: ReviewAssessmentState? = nil) -> Image? {
        guard let iconName = getIconName(result: result, assessmentState: assessmentState) else {
            return nil
        }
        return Image(iconName, bundle: .module)
    }

    func getColor(for result: Result?, assessmentState: ReviewAssessmentState? = nil) -> Color {
        if let override = assessmentState?.badgeColor { return override }
        switch self {
        case .isBuilding:
            return Color.Artemis.primaryLabel
        case .late:
            return Color.Artemis.resultLateColor
        case .missing:
            return Color.Artemis.resultFailedColor
        case .hasResult:
            guard let result else {
                return Color.Artemis.resultPendingColor
            }

            if result.isBuildFailedAndResultIsAutomatic {
                return Color.Artemis.resultFailedColor
            }
            if assessmentState == .preliminary || (assessmentState == nil && result.isResultPreliminary) {
                return Color.Artemis.resultPendingColor
            }
            if result.score == nil {
                return result.successful ?? false ? Color.Artemis.resultSuccess : Color.Artemis.resultFailedColor
            }
            if result.isOnlyCompilationTested(for: self) {
                return Color.Artemis.resultSuccess
            }
            if result.score! >= MIN_SCORE_GREEN {
                return Color.Artemis.resultSuccess
            }
            if result.score! >= MIN_SCORE_ORANGE {
                return Color.Artemis.resultSuccessBelowScore
            }
            return Color.Artemis.resultFailedColor
        default:
            return Color.Artemis.resultPendingColor
        }
    }
}

extension Double {
    var clean: String {
       return self.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", self) : String(self)
    }
}

private extension ReviewAssessmentState {
    var badgeIconName: String? {
        switch self {
        case .feedbackPending: "circle-notch-solid"
        case .feedbackFailed: "circle-xmark-solid"
        case .feedbackTimedOut: "circle-question-solid"
        default: nil
        }
    }

    var badgeColor: Color? {
        switch self {
        case .feedbackPending: Color.Artemis.artemisBlue
        case .feedbackFailed: Color.Artemis.resultFailedColor
        case .feedbackTimedOut: Color.Artemis.resultPendingColor
        default: nil
        }
    }
}
