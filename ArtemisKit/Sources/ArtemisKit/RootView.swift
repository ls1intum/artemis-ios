import Common
import CourseRegistration
import CourseView
import Dashboard
import DesignLibrary
import Login
import Messages
import Navigation
import PushNotifications
import SwiftUI
import SwiftyBeaver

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
            switch viewModel.launchState {
            case .checking, .signingOut:
                Image("Artemis-Logo", bundle: .module)
                    .resizable()
                    .scaledToFit()
                    .frame(width: .extraLargeImage)
            case .failed:
                LaunchFailureView(signOutError: viewModel.signOutError,
                                  retry: viewModel.retryAccountCheck,
                                  signOut: viewModel.signOut)
            case .finished:
                if viewModel.isLoggedIn {
                    if viewModel.didSetupNotifications {
                        contentView
                            .onChange(of: navigationController.outerPath) {
                                log.debug("NavigationController count: \(navigationController.outerPath.count)")
                            }
                            .environment(navigationController)
                            .handlesContentLinks()
                    } else {
                        PushNotificationSetupView()
                    }
                } else {
                    LoginView()
                }
            }
        }
        // Outside the content, so that links also arrive during the launch, the login and the notification setup.
        .onOpenURL { url in
            DeeplinkHandler.shared.receive(url: url)
        }
        .alert(String(localized: .deeplinkNotSupported), isPresented: Bindable(navigationController).showDeeplinkNotSupported, actions: {
            Button(.ok, role: .cancel) {
                navigationController.showDeeplinkNotSupported = false
            }
            if let url = navigationController.notSupportedUrl {
                Button(.openInBrowser) {
                    UIApplication.shared.open(url)
                }
            }
        })
        .modifier(OtherServerLinkAlertModifier(navigationController: navigationController,
                                               isPresenter: navigationController.selectedCourse == nil))
        .modifier(ForceAppUpdateViewModifier(updateRequirement: $viewModel.updateRequirement))
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                viewModel.sceneDidBecomeActive()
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
                    .offeringWayBack()
                    .navigationTransition(.zoom(sourceID: coursePath.id, in: namespace))
                    .disableSwipeDownToDismiss()
                    .modifier(OtherServerLinkAlertModifier(navigationController: navigationController, isPresenter: true))
                    .handlesContentLinks()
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
