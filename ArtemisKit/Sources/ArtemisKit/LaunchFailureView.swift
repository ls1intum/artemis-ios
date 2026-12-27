import Common
import SwiftUI

/// Shown at launch while the server cannot be reached and the app has no stored account to show the screens with.
struct LaunchFailureView: View {
    let signOutError: UserFacingError?
    let retry: () -> Void
    let signOut: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(String(localized: .launchServerUnreachableTitle), systemImage: "bolt.horizontal")
        } description: {
            Text(.launchServerUnreachableDescription)
            if let signOutError {
                Text(signOutError.title)
            }
        } actions: {
            Button(.launchRetryButton, action: retry)
                .buttonStyle(.borderedProminent)
            Button(.launchSignOutButton, role: .destructive, action: signOut)
        }
    }
}
