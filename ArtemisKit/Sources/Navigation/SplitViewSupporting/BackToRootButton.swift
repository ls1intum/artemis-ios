//
//  BackToRootButton.swift
//
//
//  Created by Anian Schleyer on 04.09.24.
//

import SwiftUI

public struct BackToRootButton: View {
    public enum Placement {
        case navBar, tabBar
    }

    @Environment(NavigationController.self) var navController

    private let placement: Placement
    private let sizeClass: UserInterfaceSizeClass?

    public init(placement: Placement, sizeClass: UserInterfaceSizeClass?) {
        self.placement = placement
        self.sizeClass = sizeClass
    }

    public var body: some View {
        if Self.isVisible(placement: placement, sizeClass: sizeClass, isPad: iPad) {
            Button {
                navController.popToRoot()
            } label: {
                backButtonLabel
            }
            .accessibilityLabel(Text(.backToCourses))
        }
    }

    /// Only show this button in the NavBar if we are on compact width,
    /// Otherwise we have a separate bar with a back button
    public static func isVisible(placement: Placement, sizeClass: UserInterfaceSizeClass?, isPad: Bool) -> Bool {
        placement != .navBar || sizeClass == .compact || !isPad
    }

    @ViewBuilder private var backButtonLabel: some View {
        Image(systemName: "chevron.backward")
            .frame(width: 45, height: 45)
            .glassToolbarStyle(enabled: placement == .navBar)
    }

    private var iPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }
}

fileprivate extension View {
    @ViewBuilder
    func glassToolbarStyle(enabled: Bool) -> some View {
        if enabled {
            glassEffect(.regular.interactive(), in: .circle)
                .offset(x: -8)
        } else {
            self
        }
    }
}
