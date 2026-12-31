import Foundation
import Messages
import SwiftUI
import SharedModels
import Common
import Navigation
import Notifications
import Quiz
import DesignLibrary

struct ExerciseListView: View {
    @Environment(NavigationController.self) var navController
    var viewModel: CourseViewModel
    @State private var columnVisibilty: NavigationSplitViewVisibility = .doubleColumn

    @State private var searchText = ""
    @State private var showQuizTraining = false

    private var selectedExercise: Binding<ExercisePath?> {
        navController.selectedPathBinding()
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibilty) {
            ScrollViewReader { value in
                List(selection: selectedExercise) {
                    if searchText.isEmpty {
                        if exerciseGroups.0.isEmpty {
                            ContentUnavailableView(String(localized: .exercisesUnavailable), systemImage: "list.bullet.clipboard")
                                .listRowSeparator(.hidden)
                        } else {
                            let groups = exerciseGroups
                            ForEach(groups.0) { exerciseGroup in
                                ExerciseListSection(course: viewModel.course, exerciseGroup: exerciseGroup, groupsInfo: groups.1)
                                    .id(exerciseGroup.id)
                            }
                        }
                    } else {
                        if searchResults.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                                .listRowSeparator(.hidden)
                        } else {
                            ForEach(searchResults) { exercise in
                                ExerciseListCell(course: viewModel.course, exercise: exercise)
                                    .listRowInsets(.init())
                            }
                        }
                    }
                }
                .environment(\.resultScorePrecision, viewModel.scorePrecision)
                .listStyle(.insetGrouped)
                .listSectionSpacing(.compact)
                .scrollContentBackground(.hidden)
                .listRowSpacing(.m)
                .searchable(text: $searchText, prompt: String(localized: .filterExercises))
                .refreshable {
                    await viewModel.refreshExercises()
                }
                .onChange(of: exerciseGroups.0) { _, newValue in
                    withAnimation {
                        if let id = newValue.first(where: { $0.exercises.first?.studentDueDate ?? .tomorrow > .now })?.id {
                            value.scrollTo(id, anchor: .top)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if hasQuizExercises {
                        Button {
                            showQuizTraining = true
                        } label: {
                            Image(systemName: "dumbbell.fill")
                                .foregroundStyle(.white)
                                .font(.title2)
                                .frame(width: 60, height: 60, alignment: .center)
                                .glassEffect(.clear.tint(.Artemis.artemisBlue).interactive(), in: .circle)
                                .shadow(color: Color.gray.opacity(0.2), radius: .m)
                        }
                        .accessibilityLabel(String(localized: .quizTrainingLabel))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .sheet(isPresented: $showQuizTraining) {
                QuizTrainingView(courseId: viewModel.course.id, scorePrecision: viewModel.scorePrecision)
                    .handlesContentLinks()
            }
            .courseToolbar()
        } detail: {
            NavigationStack(path: Bindable(navController).tabPath) {
                Group {
                    if let path = selectedExercise.wrappedValue {
                        if let course = path.coursePath.course,
                           let exercise = path.exercise {
                            ExerciseDetailView(course: course, exercise: exercise, participationDidChange: refreshExercises)
                        } else {
                            ExerciseDetailView(courseId: path.coursePath.id, exerciseId: path.id,
                                               participationDidChange: refreshExercises)
                        }
                    } else {
                        SelectDetailView()
                    }
                }
                .modifier(NavigationDestinationMessagesModifier())
                .navigationDestination(for: ExercisePath.self) { exercisePath in
                    if let course = exercisePath.coursePath.course,
                       let exercise = exercisePath.exercise {
                        ExerciseDetailView(course: course, exercise: exercise, participationDidChange: refreshExercises)
                    } else {
                        ExerciseDetailView(courseId: exercisePath.coursePath.id, exerciseId: exercisePath.id,
                                           participationDidChange: refreshExercises)
                    }
                }
            }
            // The identity belongs to the stack, not to its root. An iPhone keeps the stack of the last exercise while the
            // list is shown. A new root in that stack disappears while it is opened, which cancels what it loads.
            .id(selectedExercise.wrappedValue?.id)
        }
    }
}

private extension ExerciseListView {
    /// A started exercise has a participation, which the list shows with its status.
    @MainActor
    func refreshExercises() async {
        await viewModel.refreshExercises()
    }

    var hasQuizExercises: Bool {
        viewModel.exercisesOverview.value?.exercises?.contains(where: {
            if case .quiz = $0 {
                true
            } else {
                false
            }
        }) ?? false
    }
    var searchResults: [Exercise] {
        guard let exercises = viewModel.exercisesOverview.value?.exercises else {
            return []
        }
        return exercises.filter { exercise in
            let range = exercise.baseExercise.title?.range(of: searchText, options: [.caseInsensitive, .diacriticInsensitive])
            return range != nil
        }
    }
}

extension ExerciseListView {
    var exerciseGroups: ([ExerciseGroup], ExerciseGroupsInfo) {
        guard let exercises = viewModel.exercisesOverview.value?.exercises else {
            return ([], .init(currentDueCount: 0, futureCount: 0, pastCount: 0))
        }

        let groupedDates = exercises.reduce(into: [ExerciseGroup.GroupType: [Exercise]]()) { partialResult, exercise in
            let start = exercise.baseExercise.releaseDate
            let end = exercise.studentDueDate
            let type: ExerciseGroup.GroupType

            if let start, start > .now {
                type = .future
            } else if let end, end < .now {
                type = .past
            } else if let end, end > .now, end.timeIntervalSince(.now) <= 3 * 24 * 60 * 60 {
                type = .dueSoon
            } else if let end, end > .now {
                type = .current
            } else {
                type = .noDate
            }

            if partialResult[type] == nil {
                partialResult[type] = [exercise]
            } else {
                partialResult[type]?.append(exercise)
            }
        }

        let groups = groupedDates.map { group in
            ExerciseGroup(type: group.key, exercises: group.value.sorted(by: Self.isListedBefore))
        }

        let currentCount = groups.filter { $0.type == .current || $0.type == .dueSoon }.reduce(0) { $0 + $1.exercises.count }
        let futureCount = groups.first(where: { $0.type == .future })?.exercises.count ?? 0
        let pastCount = groups.first(where: { $0.type == .past })?.exercises.count ?? 0
        let info = ExerciseGroupsInfo(currentDueCount: currentCount, futureCount: futureCount, pastCount: pastCount)

        return (groups.sorted(by: <), info)
    }
}

private extension ExerciseListView {
    /// The latest due date comes first and no due date last. The server returns the exercises in any order, so exercises
    /// with the same due date need an order of their own to stay in their place.
    static func isListedBefore(_ lhs: Exercise, _ rhs: Exercise) -> Bool {
        let lhsDue = lhs.studentDueDate ?? .distantPast
        let rhsDue = rhs.studentDueDate ?? .distantPast
        if lhsDue != rhsDue {
            return lhsDue > rhsDue
        }
        let lhsTitle = lhs.baseExercise.title?.lowercased() ?? ""
        let rhsTitle = rhs.baseExercise.title?.lowercased() ?? ""
        if lhsTitle != rhsTitle {
            return lhsTitle < rhsTitle
        }
        return lhs.id < rhs.id
    }
}

struct ExerciseGroupsInfo {
    let currentDueCount: Int
    let futureCount: Int
    let pastCount: Int
}

struct ExerciseListSection: View {

    private let course: CourseForOverviewDTO
    @RefreshedWithParent private var exerciseGroup: ExerciseGroup

    @State private var isExpanded: Bool

    init(course: CourseForOverviewDTO, exerciseGroup: ExerciseGroup, groupsInfo: ExerciseGroupsInfo) {
        self.course = course
        _exerciseGroup = RefreshedWithParent(wrappedValue: exerciseGroup)

        let minVisibleCount = 7

        let expandByDefault = switch exerciseGroup.type {
        case .dueSoon, .current:
            true
        case .future:
            groupsInfo.currentDueCount < minVisibleCount
        case .past:
            groupsInfo.currentDueCount + groupsInfo.futureCount < minVisibleCount
        case .noDate:
            groupsInfo.currentDueCount + groupsInfo.futureCount + groupsInfo.pastCount < minVisibleCount
        }
        _isExpanded = State(wrappedValue: expandByDefault)
    }

    var body: some View {
        DisclosureGroup(
            "\(exerciseGroup.type.description) (\(String(localized: .exerciseGroupCount(exerciseGroup.exercises.count))))",
            isExpanded: $isExpanded
        ) {
            ForEach(exerciseGroup.weeklyExercises) { exercise in
                /// If more than 5 exercises, group by week as well
                if exerciseGroup.type != .noDate && exerciseGroup.exercises.count > 5 {
                    Section(exercise.id.description) {
                        WeeklyExerciseView(weeklyExercise: exercise, course: course)
                    }
                } else {
                    WeeklyExerciseView(weeklyExercise: exercise, course: course)
                }
            }
        }
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: .m, leading: 0, bottom: .m, trailing: .s))
        .listRowBackground(Color.clear)
        .listSectionSpacing(.compact)
    }
}

struct WeeklyExerciseView: View {
    @RefreshedWithParent var weeklyExercise: WeeklyExercise
    let course: CourseForOverviewDTO

    var body: some View {
        ForEach(weeklyExercise.exercises) { exercise in
            ExerciseListCell(course: course, exercise: exercise)
                .listRowInsets(EdgeInsets(top: 0, leading: -20, bottom: 0, trailing: 0))
        }
    }
}

struct WeeklyExerciseId: Identifiable, Hashable {
    let week: Int?
    let year: Int?

    var id: String {
        guard let week, let year else {
            return "undefined"
        }
        return "\(week)/\(year)"
    }

    var description: String {
        guard let startOfWeek, let endOfWeek else {
            return String(localized: .noDateAssociated)
        }
        return "\(startOfWeek.dateOnly) - \(endOfWeek.dateOnly)"
    }

    var startOfWeek: Date? {
        guard let week, let year else {
            return nil
        }
        var dateComponents = DateComponents()
        dateComponents.yearForWeekOfYear = year
        dateComponents.weekOfYear = week
        dateComponents.weekday = Calendar.current.firstWeekday
        return Calendar.current.date(from: dateComponents)
    }

    var endOfWeek: Date? {
        guard let startOfWeek else {
            return nil
        }
        return Calendar.current.date(byAdding: .day, value: 6, to: startOfWeek)
    }
}

struct WeeklyExercise: Identifiable, Hashable {
    let id: WeeklyExerciseId
    var exercises: [Exercise]
}

struct ExerciseGroup: Identifiable, Hashable, Comparable {
    static func < (lhs: ExerciseGroup, rhs: ExerciseGroup) -> Bool {
        lhs.type < rhs.type
    }

    var id: Int {
        type.hashValue
    }

    let type: GroupType
    var exercises: [Exercise]

    var weeklyExercises: [WeeklyExercise] {
        let groupedDates = exercises.reduce(into: [WeeklyExerciseId: [Exercise]]()) { partialResult, exercise in
            var week: Int?
            var year: Int?
            if let dueDate = exercise.studentDueDate {
                week = Calendar.current.component(.weekOfYear, from: dueDate)
                year = Calendar.current.component(.yearForWeekOfYear, from: dueDate)
            }

            let weeklyExerciseId = WeeklyExerciseId(week: week, year: year)

            if partialResult[weeklyExerciseId] == nil {
                partialResult[weeklyExerciseId] = [exercise]
            } else {
                partialResult[weeklyExerciseId]?.append(exercise)
            }
        }
        let weeklyExercises = groupedDates.map { week in
            WeeklyExercise(id: week.key, exercises: week.value)
        }
        return weeklyExercises.sorted {
            let lhs = $0.id.startOfWeek ?? .distantFuture
            let rhs = $1.id.startOfWeek ?? .distantFuture
            return lhs.compare(rhs) == .orderedDescending
        }
    }

    enum GroupType: Hashable, Comparable {
        case future, dueSoon, current, past, noDate

        var description: String {
            return switch self {
            case .noDate:
                String(localized: .noDateAssociated)
            case .past:
                String(localized: .past)
            case .current:
                String(localized: .current)
            case .dueSoon:
                String(localized: .dueSoon)
            case .future:
                String(localized: .future)
            }
        }
    }
}
