//
//  PathViews.swift
//
//
//  Created by Nityananda Zbil on 05.03.24.
//

import Common
import DesignLibrary
import SharedModels
import SwiftUI

public struct CoursePathView<Content: View>: View {
    @State var viewModel: CoursePathViewModel
    private var offersWayBack = false
    let content: (CourseForOverviewDTO, CourseAvailableTabsDTO) -> Content

    init(viewModel: CoursePathViewModel, content: @escaping (CourseForOverviewDTO, CourseAvailableTabsDTO) -> Content) {
        _viewModel = State(initialValue: viewModel)
        self.content = content
    }

    public var body: some View {
        DataStateView(data: $viewModel.course) {
            await viewModel.reloadCourse()
        } content: { course in
            DataStateView(data: $viewModel.tabs) {
                await viewModel.reloadTabs()
            } content: { tabs in
                content(course, tabs)
            }
        }
        .task {
            await viewModel.loadCourse()
        }
        .containerRelativeFrame(.horizontal)
        .frame(maxHeight: .infinity)
        .background(.background)
        .overlay(alignment: .topLeading) {
            if offersWayBack && !viewModel.isLoaded {
                BackToRootButton(placement: .navBar, sizeClass: .compact)
                    // The button moves itself to the leading edge of a navigation bar, which is missing here.
                    .padding(.leading, .l + .m)
            }
        }
    }
}

public extension CoursePathView {
    init(path: CoursePath, @ViewBuilder content: @escaping (CourseForOverviewDTO, CourseAvailableTabsDTO) -> Content) {
        self.init(viewModel: CoursePathViewModel(path: path), content: content)
    }

    /// Shows a button back to the courses until the course is loaded. The course itself has its own one. For a course that
    /// covers the courses, where nothing else leads back.
    func offeringWayBack() -> Self {
        var view = self
        view.offersWayBack = true
        return view
    }
}
