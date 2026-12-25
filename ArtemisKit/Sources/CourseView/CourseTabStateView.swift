import Common
import DesignLibrary
import Notifications
import SwiftUI

/// Shows the list of a course tab once it is loaded. The list has its own navigation bar with the way back to the courses,
/// so the loading and the error state get one here.
struct CourseTabStateView<T, Content: View>: View {
    @Binding var data: DataState<T>
    let retryHandler: () async -> Void
    @ViewBuilder let content: (T) -> Content

    var body: some View {
        ZStack {
            if let value = data.value {
                content(value)
            } else {
                NavigationStack {
                    DataStateView(data: $data, retryHandler: retryHandler) { _ in
                        EmptyView()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .courseToolbar()
                }
            }
        }
    }
}
