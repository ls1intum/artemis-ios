//
//  ExerciseOverviewChipsRow.swift
//  ArtemisKit
//
//  Created by Eylul Naz Can on 29.04.2025.
//

import SwiftUI
import SharedModels
import Common
import DesignLibrary

struct ExerciseOverviewChipsRow: View {
    static let durationFormat: Duration.UnitsFormatStyle = .units(allowed: [.minutes, .seconds], width: .wide)

    @RefreshedWithParent var exercise: Exercise
    let score: String

    private let relFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    var body: some View {
        FlowLayout(spacing: .s, isCentered: true) {
            gridChips
            quizChips
            assessmentChips
            specialChips
        }
        .padding(.horizontal, .m)
    }

    @ViewBuilder private var gridChips: some View {
        // Points Chip
        let maxPoints = exercise.baseExercise.maxPoints
        TwoLineChip(title: String(localized: .pointsTitle)) {
            Text(String(localized: .points(score, maxPoints?.clean ?? "0")))
        }

        // Submission Chip
        if let due = exercise.studentDueDate {
            let remaining = due.timeIntervalSinceNow
            let isLessThanADay = remaining > 0 && remaining < 86_400 // 24 * 60 * 60

            let value = (remaining > 0 && abs(remaining) < 7 * 24 * 60 * 60)
            ? relFormatter.localizedString(for: due, relativeTo: .now)
            : due.mediumDateShortTime

            let title = remaining > 0
            ? String(localized: .submissionDueTitle)
            : String(localized: .submissionClosedTitle)

            TwoLineChip(title: title) {
                Text(value)
                    .foregroundColor(isLessThanADay ? .red : Color.Artemis.primaryLabel)
            }
        }

        // Status Chip
        TwoLineChip(title: String(localized: .statusTitle)) {
            SubmissionResultStatusView(exercise: exercise, length: .short)
        }

        // Difficulty Chip
        if let difficulty = exercise.baseExercise.difficulty {
            TwoLineChip(title: String(localized: .difficultyTitle)) {
                DifficultyBar(difficulty: difficulty)
            }
        }
    }

    @ViewBuilder private var assessmentChips: some View {
        if let releaseDate = exercise.baseExercise.releaseDate {
            TwoLineChip(title: String(localized: .releaseDate)) {
                Text(releaseDate.mediumDateShortTime)
            }
        }
        if let assessmentDueDate = exercise.baseExercise.assessmentDueDate {
            TwoLineChip(title: String(localized: .assessmentDate)) {
                Text(assessmentDueDate.mediumDateShortTime)
            }
        }
        // The setting only covers automatic assessments, so without it a complaint can still be possible.
        if exercise.baseExercise.allowComplaintsForAutomaticAssessments == true {
            TwoLineChip(title: String(localized: .complaintPossible)) {
                Text(.yes)
            }
        }
    }

    // ---------------------------------------------------------------------------
    // Categories / special badges chip
    // Show WHEN at least one of:
    //   • exercise.releaseDate is in the future          → “Not released”
    //   • includedInOverallScore != .includedCompletely  → that value’s description
    //   • exercise.categories != nil                     → up to 3 category badges
    // ---------------------------------------------------------------------------
    @ViewBuilder private var specialChips: some View {
        let specialBadges: [AnyView] = {
            var badges: [AnyView] = []
            // 1. Not released
            if let release = exercise.baseExercise.releaseDate, release > .now {
                badges.append(
                    AnyView(Chip(text: String(localized: .notReleased),
                                 backgroundColor: Color.Artemis.badgeWarningColor, padding: .s))
                )
            }
            // 2. Included-in-overall-score
            if exercise.baseExercise.includedInOverallScore != .includedCompletely {
                let includedInScore = exercise.baseExercise.includedInOverallScore
                badges.append(
                    AnyView(Chip(text: includedInScore.description,
                                 backgroundColor: includedInScore.color, padding: .s))
                )
            }
            // 3. Categories (max 3, then “+ n more”)
            if let cats = exercise.baseExercise.categories, !cats.isEmpty {
                let maxVisibleCategories = 3
                for cat in cats.prefix(maxVisibleCategories) {
                    badges.append(
                        AnyView(Chip(text: cat.category,
                                     backgroundColor: UIColor(hexString: cat.colorCode).suColor,
                                     padding: .s))
                    )
                }
                let remainder = cats.count - min(cats.count, maxVisibleCategories)
                if remainder > 0 {
                    badges.append(
                        AnyView(Chip(text: String(localized: .exerciseMoreChips(remainder)),
                                     backgroundColor: Color.Artemis.badgeSecondaryColor,
                                     padding: .s))
                    )
                }
            }
            return badges
        }()
        if !specialBadges.isEmpty {
            TwoLineChip(title: String(localized: .categoryTitle)) {
                FlowLayout(spacing: .xs) {
                    ForEach(Array(specialBadges.enumerated()), id: \.offset) { _, view in
                        view
                        // disallow text wrapping instide the chip and add "..."
                            .lineLimit(1)
                            .frame(maxWidth: 220, alignment: .leading)
                            .padding(.bottom, .s)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var quizChips: some View {
        if case let .quiz(exercise) = exercise {
            if let duration = exercise.duration {
                TwoLineChip(title: String(localized: .durationTitle)) {
                    Text(Duration.seconds(duration), format: Self.durationFormat)
                }
            }
            if let mode = exercise.quizMode?.name {
                TwoLineChip(title: String(localized: .quizModeTitle)) {
                    Text(mode)
                }
            }
        }
    }
}

extension QuizMode {
    /// How the students join the quiz, in the words of the web client.
    var name: LocalizedStringResource? {
        switch self {
        case .synchronized: .quizModeSynchronized
        case .batched: .quizModeBatched
        case .individual: .quizModeIndividual
        case .unknown: nil
        }
    }
}

private struct TwoLineChip<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: .s) {
            Text(title)
                .font(.footnote.weight(.bold))
                .foregroundColor(Color.Artemis.buttonDisabledColor)
                .frame(maxWidth: .infinity, alignment: .leading)

            content
                .font(.footnote.weight(.bold))
                .foregroundColor(Color.Artemis.primaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, .m)
        .padding(.vertical, .s)
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.Artemis.cardBorderColor, lineWidth: 1)
        )
    }
}

struct DifficultyBar: View {
    let difficulty: Difficulty

    private var fillCount: Int {
        switch difficulty {
        case .EASY: return 1
        case .MEDIUM: return 2
        case .HARD: return 3
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...3, id: \.self) { index in
                RoundedRectangle(cornerRadius: 4)
                    .frame(width: 20, height: 10)
                    .foregroundColor(index <= fillCount ? difficulty.color : difficulty.color.opacity(0.2))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(difficulty.description)
    }
}
