//
//  CourseHandler.swift
//  
//
//  Created by Sven Andabaka on 11.04.23.
//

import Foundation

private enum CourseTab: String, RawRepresentable {
    case exercises, lectures, messages, faq, iris, unknown
}

struct CourseHandler: Deeplink {

    private let courseId: Int
    private let courseTab: CourseTab?
    private let url: URL

    static func build(from url: URL) -> CourseHandler? {
        guard let indexOfCourseId = url.pathComponents.firstIndex(where: { $0 == "courses" }),
              url.pathComponents.count > indexOfCourseId + 1,
              let courseId = Int(url.pathComponents[indexOfCourseId + 1]),
              url.pathComponents.count <= indexOfCourseId + 3 else { return nil }

        var courseTab: CourseTab?
        if url.pathComponents.count > indexOfCourseId + 2 {
            let path = url.pathComponents[indexOfCourseId + 2]
            switch path {
            case CourseTab.exercises.rawValue:
                courseTab = .exercises
            case CourseTab.lectures.rawValue:
                courseTab = .lectures
            case CourseTab.messages.rawValue:
                courseTab = .messages
            case CourseTab.faq.rawValue:
                courseTab = .faq
            case CourseTab.iris.rawValue:
                courseTab = .iris
            default:
                courseTab = .unknown
            }
        }

        return CourseHandler(courseId: courseId, courseTab: courseTab, url: url)
    }

    func handle(with navigationController: NavigationController) {
        if let courseTab {
            switch courseTab {
            case .exercises:
                navigationController.setTab(identifier: .exercise)
            case .lectures:
                navigationController.setTab(identifier: .lecture)
            case .messages:
                navigationController.setTab(identifier: .communication)
            case .faq:
                navigationController.setTab(identifier: .faq)
            case .iris:
                navigationController.setTab(identifier: .iris)
            case .unknown:
                navigationController.popToRoot()
                navigationController.showDeeplinkNotSupported(url: url)
                return
            }
        } else {
            navigationController.setTab(identifier: .exercise)
        }

        navigationController.goToCourse(id: courseId)
    }
}
