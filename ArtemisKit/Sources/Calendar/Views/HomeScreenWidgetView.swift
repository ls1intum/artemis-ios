//
//  HomeScreenWidgetView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 29.04.26.
//

import SwiftUI
import WidgetKit

public struct HomeScreenWidgetView: View {
    @Environment(\.widgetFamily) private var family

    let entry: CalendarWidgetEntry

    public init(entry: CalendarWidgetEntry) {
        self.entry = entry
    }

    public var body: some View {
        if entry.needsConfiguration {
            ContentUnavailableView(isSmall ? String(localized: .notConfiguredShort) : String(localized: .notConfigured),
                                   systemImage: "wrench.adjustable",
                                   description: Text(isSmall ? String(localized: .configureDetailShort) : String(localized: .configureDetail)))
        } else if entry.error {
            ContentUnavailableView(isSmall ? String(localized: .failedLoadingShort) : String(localized: .failedLoading),
                                   systemImage: "antenna.radiowaves.left.and.right.slash")
        } else if entry.upcomingEvents.isEmpty {
            Text(isSmall ? String(localized: .noUpcomingEventsShort) : String(localized: .noUpcomingEvents))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        } else {
            if isSmall {
                SmallWidgetView(events: entry.upcomingEvents)
            } else {
                MediumWidgetView(events: entry.upcomingEvents)
            }
        }
    }

    private var isSmall: Bool {
        family == .systemSmall
    }
}
