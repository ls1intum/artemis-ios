//
//  OtherServerLinkAlertModifier.swift
//  ArtemisKit
//

import Navigation
import RswiftResources
import SwiftUI

/// Shows ``NavigationController/otherServerLink``.
///
/// An open course is a full screen cover, and a view below a cover cannot present an alert. So the root and the
/// course cover both attach this modifier, and `isPresenter` lets only the one that is on screen present it.
struct OtherServerLinkAlertModifier: ViewModifier {
    let navigationController: NavigationController
    let isPresenter: Bool

    func body(content: Content) -> some View {
        content
            .alert(R.string.localizable.deeplinkOtherServerTitle(),
                   isPresented: isPresented,
                   presenting: navigationController.otherServerLink) { link in
                Button(R.string.localizable.ok(), role: .cancel) {}
                Button(R.string.localizable.openInBrowser()) {
                    UIApplication.shared.open(link.url)
                }
            } message: { link in
                Text(R.string.localizable.deeplinkOtherServerMessage(link.linkHost, link.serverHost))
            }
    }

    private var isPresented: Binding<Bool> {
        Binding {
            isPresenter && navigationController.isShowingOtherServerLink
        } set: { isShowing in
            navigationController.isShowingOtherServerLink = isShowing
        }
    }
}
