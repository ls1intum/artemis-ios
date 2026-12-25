//
//  LectureTabView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 16.09.26.
//

import Common
import SwiftUI

struct LectureTabView: View {
    @Bindable var viewModel: CourseViewModel
    let showFaqButton: Bool

    var body: some View {
        CourseTabStateView(data: $viewModel.lecturesOverview) {
            await viewModel.refreshLectures()
        } content: { _ in
            LectureListView(viewModel: viewModel, showFaqButton: showFaqButton)
        }
        .task(id: "loadLectures") {
            if case .done = viewModel.lecturesOverview {
                return
            }
            await viewModel.refreshLectures()
        }
    }
}
