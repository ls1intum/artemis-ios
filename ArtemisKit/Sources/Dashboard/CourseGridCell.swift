//
//  CourseGridCell.swift
//
//
//  Created by Nityananda Zbil on 19.03.24.
//

import DesignLibrary
import Navigation
import SharedModels
import SwiftUI

struct CourseGridCell: View {
    @Environment(NavigationController.self) private var navigationController
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let courseForDashboard: CourseForDashboardDTO
    let viewModel: DashboardViewModel

    /// A student without any points has statistics too. Only a course without reachable points has none.
    var statistics: CourseScore? {
        guard let totalScores = courseForDashboard.totalScores, totalScores.reachablePoints > 0 else {
            return nil
        }
        return totalScores
    }

    var nextExercise: Exercise? {
        // filters out every already successful (100%) exercise, only exercises left that still need work
        let exercisesWithOpenTasks = courseForDashboard.course.upcomingExercises.filter { exercise in
            if let participation = exercise.baseExercise.studentParticipations?.first,
               let submission = participation.baseParticipation.submissions?.first,
               let result = submission.baseSubmission.results?.first,
               let success = result?.successful {
                return !success
            }
            return true
        }
        return exercisesWithOpenTasks.first
    }

    var body: some View {
        Button {
            navigationController.selectedCourse = CoursePath(id: courseForDashboard.id)
            Task {
                // Update recents with a delay to not update grid during navigation transition
                try? await Task.sleep(for: .seconds(1))
                viewModel.addToRecents(courseId: courseForDashboard.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                header
                content
            }
            .cardModifier(backgroundColor: .clear, hasBorder: true)
        }
        .buttonStyle(.plain)
    }
}

private extension CourseGridCell {
    var header: some View {
        HStack(alignment: .center, spacing: .m) {
            ArtemisAsyncImage(imageURL: courseForDashboard.course.courseIconURL) {
                if let firstChar = courseForDashboard.course.displayTitle.first {
                    Text(String(firstChar))
                        .font(.largeTitle)
                        .minimumScaleFactor(0.5)
                        .frame(width: .largeImage * 1.25, height: .largeImage * 1.25, alignment: .center)
                        .background(.regularMaterial, in: .circle)
                }
            }
            .clipShape(.circle)
            .frame(width: .largeImage * 1.25, height: .largeImage * 1.25)

            Spacer()

            // If title spans multiple lines, push it to the leading edge
            // Otherwise it looks stupid
            let title = courseForDashboard.course.displayTitle
            ViewThatFits(in: .horizontal) {
                Text(title)
                    .font(.title3)
                    .lineLimit(1)

                Text(title)
                    .font(.title3)
                    .multilineTextAlignment(.leading)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(headerTextColor)

            Spacer()
        }
        .frame(minHeight: .largeImage * 1.25)
        .padding(.m)
        .frame(maxWidth: .infinity)
        .background(courseForDashboard.course.courseColor)
    }

    // Ensure contrast between background and title color is big enough
    var headerTextColor: Color {
        guard let color = courseForDashboard.course.color,
              let colorComponents = UIColor(hexString: color).cgColor.components,
              colorComponents.count >= 3 else {
            return .white
        }
        let r = colorComponents[0]
        let g = colorComponents[1]
        let b = colorComponents[2]
        let brightness = (r * 299 + g * 587 + b * 114) / 3.9
        if brightness >= 128 {
            return .black
        } else {
            return .white
        }
    }

    var content: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: .m))
            : AnyLayout(HStackLayout(alignment: .center, spacing: .m))
        return layout {
            information
            statisticsChart
        }
        .frame(minHeight: .xxxl)
        .padding(.l)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }

    var information: some View {
        VStack(alignment: .leading) {
            Text(.dashboardScoreTitle)
                .foregroundStyle(.secondary)
                .fontWeight(.medium)
            Group {
                if let totalScore = statistics {
                    let achieved = round(totalScore.studentScores.absoluteScore * 10) / 10
                    let possible = round(totalScore.reachablePoints * 10) / 10
                    Text(String(localized: .dashboardScoreLabel(achieved.clean, possible.clean)))
                } else {
                    Text(.dashboardNoStatisticsAvailable)
                }
            }
            .fontWeight(.semibold)

            Divider()
                .frame(height: .xxs)
                .overlay(.gray)
                .padding(.vertical, .s)

            Text(.dashboardNextExerciseLabel)
                .foregroundStyle(.secondary)
                .fontWeight(.medium)
            Group {
                if let nextExercise,
                   let nextExerciseTitle = nextExercise.baseExercise.title {
                    Text(nextExerciseTitle)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .onTapGesture {
                            navigationController.goToExercise(courseId: courseForDashboard.id, exerciseId: nextExercise.id)
                        }
                } else {
                    Text(.dashboardNoExercisePlannedLabel)
                }
            }
            .fontWeight(.semibold)
        }
    }

    @ViewBuilder var statisticsChart: some View {
        if let totalScore = statistics {
            ProgressBar(
                value: totalScore.studentScores.absoluteScore,
                total: totalScore.reachablePoints
            )
            .foregroundStyle(Color.Artemis.secondaryLabel)
            // The number has to fit into the ring, which does not grow.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: .xxxl, height: .xxxl)
            .padding(.leading)
        }
    }
}

private extension Double {
    var clean: String {
       return self.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", self) : String(self)
    }
}

#Preview {
    CourseGridCell(courseForDashboard: CourseServiceStub.course, viewModel: .init())
}
