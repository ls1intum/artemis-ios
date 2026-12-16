import Account
import Common
import CourseRegistration
import CourseView
import DesignLibrary
import Navigation
import Notifications
import RswiftResources
import SharedModels
import SwiftUI

/// Display the course grid.
public struct DashboardView: View {

    @State private var viewModel = DashboardViewModel()
    private let namespace: Namespace.ID

    public init(namespace: Namespace.ID) {
        self.namespace = namespace
    }

    public var body: some View {
        CourseGrid(namespace: namespace, viewModel: viewModel)
            .navigationTitle(Text(R.string.localizable.dashboardTitle()))
            .navigationBarBackButtonHidden()
            .accountMenu(error: Binding(
                get: {
                    viewModel.error
                }, set: { error in
                    if let error {
                        viewModel.error = error
                        viewModel.showError = true
                    }
                }),
                about: .artemis
            )
            // The about screen is a sheet of the account menu and inherits this. Its links are the legal pages of the
            // server and the project's pages, which the app has no screens for.
            .opensLinksInSystem()
            .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
    }
}
