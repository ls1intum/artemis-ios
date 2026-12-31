//
//  CourseTabNavigation.swift
//  ArtemisKit
//

import Navigation
import SwiftUI

/// The navigation bar of a course tab for as long as its split view is not shown, for example while the tab is loading.
///
/// An iPad has the way back next to the tab bar and gets no navigation here. There, a navigation bar that is replaced by a
/// split view makes the floating tab bar cover the navigation bars of the split view until the next rotation.
public struct CourseTabNavigation<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    private let isPad: Bool
    private let content: Content

    public init(isPad: Bool = UIDevice.current.userInterfaceIdiom == .pad, @ViewBuilder content: () -> Content) {
        self.isPad = isPad
        self.content = content()
    }

    public var body: some View {
        if BackToRootButton.isVisible(placement: .navBar, sizeClass: sizeClass, isPad: isPad) {
            NavigationStack {
                content
                    .courseToolbar()
            }
        } else {
            content
        }
    }
}
