import Common
import CourseRegistration
import CourseView
import Dashboard
import Login
import Messages
import Navigation
import PushNotifications
import SwiftUI

public struct RootView: View {

    @Namespace private var namespace
    @Environment(\.scenePhase) var scenePhase
    @State private var viewModel = RootViewModel()

    private let navigationController: NavigationController

    public init(navigationController: NavigationController) {
        self.navigationController = navigationController
    }

    public var body: some View {
        Group {
            if viewModel.isLoading {
                Image("Artemis-Logo", bundle: .module)
                    .resizable()
                    .scaledToFit()
                    .frame(width: .extraLargeImage)
            } else {
                if viewModel.isLoggedIn {
                    if viewModel.didSetupNotifications {
                        contentView
                            .onChange(of: navigationController.outerPath) {
                                log.debug("NavigationController count: \(navigationController.outerPath.count)")
                            }
                            .environment(navigationController)
                            .onOpenURL { url in
                                DeeplinkHandler.shared.receive(url: url)
                            }
                            .environment(\.openURL, OpenURLAction { url in
                                if DeeplinkHandler.shared.handle(url: url) {
                                    return .handled
                                } else {
                                    return .systemAction
                                }
                            })
                    } else {
                        PushNotificationSetupView()
                    }
                } else {
                    LoginView()
                }
            }
        }
        .alert(R.string.localizable.deeplinkNotSupported(), isPresented: Bindable(navigationController).showDeeplinkNotSupported, actions: {
            Button(R.string.localizable.ok(), role: .cancel) {
                navigationController.showDeeplinkNotSupported = false
            }
            if let url = navigationController.notSupportedUrl {
                Button(R.string.localizable.openInBrowser()) {
                    UIApplication.shared.open(url)
                }
            }
        })
        .alert(R.string.localizable.deeplinkOtherServerTitle(),
               isPresented: Bindable(navigationController).isShowingOtherServerLink,
               presenting: navigationController.otherServerLink) { link in
            Button(R.string.localizable.ok(), role: .cancel) {}
            Button(R.string.localizable.openInBrowser()) {
                UIApplication.shared.open(link.url)
            }
        } message: { link in
            Text(R.string.localizable.deeplinkOtherServerMessage(link.linkHost, link.serverHost))
        }
        .modifier(ForceAppUpdateViewModifier(updateRequirement: $viewModel.updateRequirement))
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                Task { await viewModel.checkFeaturesAndUpdates() }
            }
        }
    }
}

extension RootView {
    @ViewBuilder var contentView: some View {
        ZStack {
            NavigationStack {
                DashboardView(namespace: namespace)
            }
            .fullScreenCover(item: Bindable(navigationController).selectedCourse) { coursePath in
                CoursePathView(path: coursePath)
                    .navigationTransition(.zoom(sourceID: coursePath.id, in: namespace))
                    .disableSwipeDownToDismiss()
            }
            .zIndex(0)

            NavigationStack(path: Bindable(navigationController).outerPath) {
                Color.clear
                    .modifier(NavigationDestinationRootViewModifier())
            }
            .toolbarBackground(.hidden)
            .opacity(navigationController.outerPath.isEmpty ? 0 : 1)
            .zIndex(2)
        }
    }
}

public struct NavigationDestinationRootViewModifier: ViewModifier {
    public func body(content: Content) -> some View {
        content
            .navigationDestination(for: CoursePath.self, destination: CoursePathView.init)
            .navigationDestination(for: ExercisePath.self) { exercisePath in
                if let course = exercisePath.coursePath.course,
                   let exercise = exercisePath.exercise {
                    ExerciseDetailView(course: course, exercise: exercise)
                } else {
                    ExerciseDetailView(courseId: exercisePath.coursePath.id, exerciseId: exercisePath.id)
                }
            }
            .navigationDestination(for: LecturePath.self) { lecturePath in
                if let course = lecturePath.coursePath.course {
                    LectureDetailView(course: course, lectureId: lecturePath.id, target: lecturePath.target)
                } else {
                    LectureDetailView(courseId: lecturePath.coursePath.id, lectureId: lecturePath.id, target: lecturePath.target)
                }
            }
            .modifier(NavigationDestinationMessagesModifier())
    }
}
