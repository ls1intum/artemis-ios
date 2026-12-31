import Common
import Navigation
import Observation
import SharedModels
import SwiftUI
import XCTest
@testable import CourseView

/// Two states of an exercise are equal although its participation changed, and SwiftUI skips views with equal values. The
/// status still has to follow the participation, in the exercise itself and in the list of exercises.
@MainActor
final class ExerciseStatusUpdateTests: XCTestCase {
    private struct Probe<Content: View>: View {
        let model: StatusModel
        @ViewBuilder let content: (Exercise) -> Content

        var body: some View {
            if let exercise = model.exercise.value {
                content(exercise)
            }
        }
    }

    private func quiz(submitted: Bool) throws -> Exercise {
        let json = """
        {"type": "quiz", "id": 1, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY", "quizEnded": false,
         "studentParticipations": [{"type": "student", "id": 2, "initializationState": "INITIALIZED",
         "submissions": [{"submissionExerciseType": "quiz", "id": 3, "submitted": \(submitted)}]}]}
        """
        return try JSONDecoder().decode(Exercise.self, from: Data(json.utf8))
    }

    /// The texts of the two states need a different size, which shows whether the view was updated. A view can need the same
    /// size for both at some widths, so the first width that tells them apart is used.
    private func assertFollowsParticipation<Content: View>(
        file: StaticString = #filePath,
        line: UInt = #line,
        @ViewBuilder content: @escaping (Exercise) -> Content
    ) async throws {
        let started = try quiz(submitted: false)
        let submitted = try quiz(submitted: true)
        func freshHeight(_ exercise: Exercise, width: CGFloat) -> CGFloat {
            height(of: UIHostingController(rootView: content(exercise)), width: width)
        }
        let width = try XCTUnwrap(stride(from: 100, to: 600, by: 10).first { freshHeight(started, width: $0) != freshHeight(submitted, width: $0) },
                                  file: file, line: line)
        let model = StatusModel(exercise: started)
        let host = UIHostingController(rootView: Probe(model: model, content: content))
        XCTAssertEqual(height(of: host, width: width), freshHeight(started, width: width), file: file, line: line)

        model.exercise = .done(response: submitted)
        await Task.yield()

        XCTAssertEqual(height(of: host, width: width), freshHeight(submitted, width: width), file: file, line: line)
    }

    private func height<Content: View>(of host: UIHostingController<Content>, width: CGFloat) -> CGFloat {
        host.sizeThatFits(in: CGSize(width: width, height: CGFloat.infinity)).height
    }

    func testStatusFollowsTheParticipation() async throws {
        try await assertFollowsParticipation {
            SubmissionResultStatusView(exercise: $0)
        }
    }

    func testChipsOfTheExerciseFollowTheParticipation() async throws {
        try await assertFollowsParticipation {
            ExerciseOverviewChipsRow(exercise: $0, score: "0")
        }
    }

    func testListOfExercisesFollowsTheParticipation() async throws {
        try await assertFollowsParticipation { exercise in
            VStack {
                ExerciseListSection(course: .mock, exerciseGroup: .init(type: .dueSoon, exercises: [exercise]),
                                    groupsInfo: .init(currentDueCount: 1, futureCount: 0, pastCount: 0))
            }
            .environment(NavigationController())
            .dynamicTypeSize(.accessibility5)
        }
    }
}

@MainActor
@Observable
private final class StatusModel {
    var exercise: DataState<Exercise>

    init(exercise: Exercise) {
        self.exercise = .done(response: exercise)
    }
}
