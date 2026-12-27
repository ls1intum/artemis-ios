//
//  PathViewModels.swift
//
//
//  Created by Nityananda Zbil on 05.03.24.
//

import Common
import Extensions
import SharedModels
import SharedServices
import SwiftUI

@MainActor
@Observable
final class CoursePathViewModel {
    let path: CoursePath
    var course: DataState<CourseForOverviewDTO>
    var tabs: DataState<CourseAvailableTabsDTO>

    /// Whether the course is shown, instead of the loading or the error state.
    var isLoaded: Bool {
        course.value != nil && tabs.value != nil
    }

    private let courseService: CourseService
    @ObservationIgnored private var runningLoad: Task<Void, Never>?

    init(path: CoursePath, courseService: CourseService = CourseServiceFactory.shared) {
        self.path = path
        self.course = path.course.map(DataState.done) ?? .loading
        self.tabs = path.tabs.map(DataState.done) ?? .loading
        self.courseService = courseService
    }

    func reloadCourse() async {
        self.course = await courseService.getCourse(courseId: path.id)
    }

    func reloadTabs() async {
        self.tabs = await courseService.getAvailableTabs(courseId: path.id)
    }

    func loadCourse() async {
        // If course is already loaded, skip this
        switch (course, tabs) {
        case (.done, .done):
            return
        default:
            break
        }

        // In a task of its own, because the presentation of the course can cancel the task of the view although the course
        // stays, and SwiftUI does not start that task again. A view that appears again waits for the same load.
        let load = runningLoad ?? Task {
            await requestCourse()
            runningLoad = nil
        }
        runningLoad = load
        await load.value
    }

    private func requestCourse() async {
        async let course = await courseService.getCourse(courseId: path.id)
        async let tabs = await courseService.getAvailableTabs(courseId: path.id)

        self.course = await course
        self.tabs = await tabs
    }
}
