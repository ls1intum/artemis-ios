import Common
import DesignLibrary
import Navigation
import SharedModels
import SwiftUI
import Extensions

/// This stack sits above the course's tab/split views so study pages use the
/// entire window on iPad while retaining the exact originating view underneath.
struct LectureMediaNavigation: View {
    @Environment(NavigationController.self) private var navigation
    let course: CourseForOverviewDTO

    var body: some View {
        NavigationStack(path: pushedPaths) {
            Color.clear
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: LectureMediaPath.self) { path in
                    LectureMediaPage(course: course, path: path)
                        .toolbar(.visible, for: .navigationBar)
                }
        }
        .opacity(pushedPaths.wrappedValue.isEmpty ? 0 : 1)
        .allowsHitTesting(!pushedPaths.wrappedValue.isEmpty)
        .accessibilityHidden(pushedPaths.wrappedValue.isEmpty)
        .sheet(item: attachmentSheet) { path in
            NavigationStack {
                LectureMediaPage(course: course, path: path)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(R.string.localizable.close(), systemImage: "xmark") {
                                attachmentSheet.wrappedValue = nil
                            }
                            .labelStyle(.iconOnly)
                        }
                    }
            }
        }
    }

    private var pushedPaths: Binding<[LectureMediaPath]> {
        Binding {
            navigation.lectureMediaPath.filter { !$0.presentsAttachmentSheet }
        } set: { paths in
            if !navigation.lectureMediaPath.contains(where: \.presentsAttachmentSheet) {
                navigation.lectureMediaPath = paths
            }
        }
    }

    private var attachmentSheet: Binding<LectureMediaPath?> {
        Binding {
            navigation.lectureMediaPath.last(where: \.presentsAttachmentSheet)
        } set: { path in
            if path == nil {
                navigation.lectureMediaPath.removeAll(where: \.presentsAttachmentSheet)
            }
        }
    }
}

struct LectureMediaPage: View {
    let path: LectureMediaPath
    @LazyViewModel private var viewModel: LectureDetailViewModel

    init(course: CourseForOverviewDTO, path: LectureMediaPath) {
        self.init(viewModel: LectureDetailViewModel(course: course, lectureId: path.lectureId), path: path)
    }

    init(viewModel: LectureDetailViewModel, path: LectureMediaPath) {
        self.path = path
        _viewModel = LazyViewModel(wrappedValue: viewModel)
    }

    var body: some View {
        DataStateView(data: $viewModel.lecture, retryHandler: { await viewModel.retryTarget() }) { lecture in
            if path.target == nil {
                AttachmentUnitContent(attachmentUnit: nil, lectureId: path.lectureId, lectureName: lecture.title ?? "",
                                      identity: "course/\(path.courseId)/lecture/\(path.lectureId)/merged")
            } else if let presentation = viewModel.targetPresentation {
                LectureUnitContent(unit: presentation.unit,
                                   identity: "course/\(path.courseId)/lecture/\(path.lectureId)/unit/\(presentation.unit.id)",
                                   explicitPage: path.target?.page,
                                   originalSlideNumber: path.target?.originalSlideNumber,
                                   visibleSlideNumbers: path.target?.visibleSlideNumbers,
                                   studentVersion: presentation.studentVersion,
                                   refreshSlide: slideRefresh,
                                   preferredMedia: path.target?.preferredMedia)
                .onAppear { viewModel.completePresentedUnitIfNeeded() }
            } else {
                ContentUnavailableView {
                    Label(R.string.localizable.lectureUnitUnavailable(), systemImage: "doc.questionmark")
                } description: {
                    Text(R.string.localizable.lectureUnitCouldNotBeOpened())
                } actions: {
                    Button(R.string.localizable.retry()) { Task { await viewModel.retryTarget() } }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .navigationTitle(viewModel.targetPresentation?.unit.baseUnit.name ?? viewModel.lecture.value?.title ?? "Lecture")
        .navigationBarTitleDisplayMode(.inline)
        .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
        .task {
            viewModel.configureTarget(path.target)
            await viewModel.loadLecture()
        }
    }

    private var slideRefresh: (() async -> DataState<LectureSlideAccess>)? {
        guard let target = path.target, target.slideId != nil || target.originalSlideNumber != nil else { return nil }
        return { await viewModel.refreshSlideAccess(for: target) }
    }
}
