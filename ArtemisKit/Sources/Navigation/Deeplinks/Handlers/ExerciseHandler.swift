//
//  File.swift
//  
//
//  Created by Sven Andabaka on 09.04.23.
//

import Foundation

struct ExerciseHandler: Deeplink {

    let courseId: Int
    let exerciseId: Int

    static func build(from url: URL) -> ExerciseHandler? {
        guard let indexOfCourseId = url.pathComponents.firstIndex(where: { $0 == "courses" }),
              url.pathComponents.count > indexOfCourseId + 1,
              let courseId = Int(url.pathComponents[indexOfCourseId + 1]),
              let indexOfExerciseId = url.pathComponents.firstIndex(where: { $0 == "exercises" }),
              let exerciseId = Self.exerciseId(in: url.pathComponents.dropFirst(indexOfExerciseId + 1)),
              let urlComponent = URLComponents(string: url.absoluteString),
              !(urlComponent.queryItems?.contains(where: { $0.name == "postId" }) ?? false) else { return nil }

        return ExerciseHandler(courseId: courseId, exerciseId: exerciseId)
    }

    /// The web client puts the type before the id where a student works on the exercise, for example `text-exercises/5`.
    private static func exerciseId(in components: ArraySlice<String>) -> Int? {
        guard let first = components.first else { return nil }
        return Int(first) ?? (first.hasSuffix("-exercises") ? components.dropFirst().first.flatMap(Int.init) : nil)
    }

    func handle(with navigationController: NavigationController) {
        navigationController.goToExercise(courseId: courseId, exerciseId: exerciseId)
    }
}
