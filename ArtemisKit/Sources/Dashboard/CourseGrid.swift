//
//  CourseGridView.swift
//
//
//  Created by Nityananda Zbil on 29.11.23.
//

import Common
import CourseRegistration
import DesignLibrary
import Navigation
import ProfileInfo
import Search
import SharedModels
import SwiftUI

struct CourseGrid: View {
    private static let layout = [GridItem(.adaptive(minimum: 380, maximum: .infinity), spacing: .l, alignment: .top)]
    let namespace: Namespace.ID

    @Environment(NavigationController.self) private var navigationController
    @FeatureAvailability(.globalSearch) private var globalSearchAvailable

    @Bindable var viewModel: DashboardViewModel
    @State private var didEnroll = false
    @FocusState private var searchFocused

    var body: some View {
        DataStateView(data: $viewModel.coursesForDashboard) {
            await loadCourses()
        } content: { _ in
            ScrollView {
                if !viewModel.searchText.isEmpty || searchFocused {
                    GlobalSearchSection()
                        .padding(.m)
                        .background(.quinary, in: .rect(cornerRadius: .l))
                }

                if !viewModel.recentCourses.isEmpty && viewModel.searchText.isEmpty {
                    Text(.recentlyAccessed)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, searchFocused ? .m : 0)

                    LazyVGrid(columns: Self.layout, spacing: .l) {
                        ForEach(viewModel.recentCourses) { course in
                            CourseGridCell(courseForDashboard: course, viewModel: viewModel)
                                .matchedTransitionSource(id: course.id, in: namespace)
                        }
                    }

                    Text(.otherCourses)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, .l)
                }
                LazyVGrid(columns: Self.layout, spacing: .l) {
                    ForEach(viewModel.otherCourses) { course in
                        CourseGridCell(courseForDashboard: course, viewModel: viewModel)
                    }
                }
                if viewModel.filteredCourses.isEmpty && !viewModel.searchText.isEmpty && !globalSearchAvailable {
                    ContentUnavailableView.search
                }

                Button(.dashboardRegisterForCourseButton) {
                    viewModel.isCourseRegistrationPresented = true
                }
                .buttonStyle(ArtemisButton())
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .animation(.default, value: searchFocused)
            .contentMargins(.horizontal, .l, for: .scrollContent)
            .globalSearchable(searchText: $viewModel.searchText)
            .searchFocused($searchFocused)
            .onChange(of: navigationController.selectedCourse?.id) { _, openedCourse in
                // The dashboard stays below an opened course, and so would the keyboard of its search field.
                if openedCourse != nil {
                    searchFocused = false
                }
            }
            .onChange(of: viewModel.isCourseRegistrationPresented) { _, isPresented in
                // The keyboard would also stay above the sheet.
                if isPresented {
                    searchFocused = false
                }
            }
            .refreshable {
                await loadCourses()
            }
        }
        .sheet(isPresented: $viewModel.isCourseRegistrationPresented, onDismiss: reloadAfterEnrollment) {
            CourseRegistrationView(service: viewModel.courseRegistrationService) {
                didEnroll = true
                if viewModel.isCourseRegistrationPresented {
                    viewModel.isCourseRegistrationPresented = false
                } else {
                    // The user closed the sheet before the server answered.
                    reloadAfterEnrollment()
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu(.sortCourses, systemImage: "arrow.up.arrow.down") {
                    Picker(.sortCourses, selection: $viewModel.sortOrder) {
                        Text(.sortTitleAscending).tag(SortOrder.forward)
                        Text(.sortTitleDescending).tag(SortOrder.reverse)
                    }
                }
            }
        }
        .task {
            await loadCourses()
        }
    }

    private func loadCourses() async {
        await viewModel.loadCourses(isCovered: { navigationController.selectedCourse != nil || viewModel.isCourseRegistrationPresented })
    }

    /// Waits for the sheet to close, because an alert about a failure cannot be shown before.
    private func reloadAfterEnrollment() {
        guard didEnroll else {
            return
        }
        didEnroll = false
        Task {
            await loadCourses()
        }
    }
}

#Preview {
    CourseGrid(namespace: Namespace().wrappedValue, viewModel: DashboardViewModel(courseService: CourseServiceStub()))
        .environment(NavigationController())
}
