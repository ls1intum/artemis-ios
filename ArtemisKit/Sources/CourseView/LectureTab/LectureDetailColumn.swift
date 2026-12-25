import Messages
import Navigation
import SwiftUI

/// The detail column of the lecture tab. An exercise unit of a lecture opens on top of its lecture, so that Back returns there.
struct LectureDetailColumn: View {
    @Environment(NavigationController.self) private var navController
    let viewModel: CourseViewModel

    var body: some View {
        NavigationStack(path: Bindable(navController).tabPath) {
            Group {
                if let path = navController.selectedPath as? LecturePath {
                    Group {
                        if let course = path.coursePath.course {
                            LectureDetailView(course: course, lectureId: path.id, target: path.target)
                        } else {
                            LectureDetailView(courseId: path.coursePath.id, lectureId: path.id, target: path.target)
                        }
                    }
                    .id(path.presentationIdentity)
                } else {
                    SelectDetailView()
                }
            }
            .modifier(NavigationDestinationMessagesModifier())
            .navigationDestination(for: LecturePath.self) { lecturePath in
                if let course = lecturePath.coursePath.course {
                    LectureDetailView(course: course, lectureId: lecturePath.id, target: lecturePath.target)
                } else {
                    LectureDetailView(courseId: lecturePath.coursePath.id, lectureId: lecturePath.id, target: lecturePath.target)
                }
            }
            .navigationDestination(for: ExercisePath.self) { exercisePath in
                if let course = exercisePath.coursePath.course,
                   let exercise = exercisePath.exercise {
                    ExerciseDetailView(course: course, exercise: exercise, participationDidChange: viewModel.refreshExercises)
                } else {
                    ExerciseDetailView(courseId: exercisePath.coursePath.id, exerciseId: exercisePath.id,
                                       participationDidChange: viewModel.refreshExercises)
                }
            }
        }
    }
}
