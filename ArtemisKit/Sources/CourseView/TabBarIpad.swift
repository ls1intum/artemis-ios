//
//  TabBarIpad.swift
//
//
//  Created by Anian Schleyer on 08.09.24.
//

import Navigation
import Notifications
import SwiftUI

/// Tab Bar Background for iPadOS 18
/// Since the Tab Bar is at the top, we can use this space for our back button.
///
/// This wraps the whole `TabView` and not the content of a tab. iPadOS decides per tab, and again after a rotation, whether
/// the content starts below the floating tab bar or behind it. Only outside of the tabs the buttons stay next to the bar.
struct TabBarIpad<Content: View>: View {
    let selectedTab: TabIdentifier
    var isPad = UIDevice.current.userInterfaceIdiom == .pad
    @ViewBuilder var content: () -> Content
    @Environment(\.horizontalSizeClass) var sizeClass

    var body: some View {
        // The content has one place for every tab and size, as another one would discard its state, for example a search.
        ZStack(alignment: .top) {
            if isFloatingTabBarShown {
                courseButtons
                    .zIndex(1)
            }
            content()
        }
    }

    /// Otherwise the old Tab Bar is shown, or the search, which has the buttons in its own navigation bar.
    private var isFloatingTabBarShown: Bool {
        isPad && sizeClass != .compact && selectedTab != .search
    }

    private var courseButtons: some View {
        HStack(alignment: .center) {
            BackToRootButton(placement: .tabBar, sizeClass: sizeClass)
                .frame(width: 45, height: 45)
                .glassEffect(.regular.interactive(), in: .circle)
            Spacer()
            CourseShareButton(placement: .tabBar, sizeClass: sizeClass)
                .frame(width: 45, height: 45)
                .glassEffect(.regular.interactive(), in: .circle)
            NotificationToolbarButton(placement: .tabBar, sizeClass: sizeClass)
                .frame(width: 45, height: 45)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .imageScale(.large)
        .padding(.horizontal)
        .frame(height: 50)
        .frame(maxWidth: .infinity)
    }
}
