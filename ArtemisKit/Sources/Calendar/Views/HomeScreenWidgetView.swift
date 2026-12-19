//
//  HomeScreenWidgetView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 29.04.26.
//

import SharedModels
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
        } else if upcomingEvents.isEmpty {
            Text(isSmall ? String(localized: .noUpcomingEventsShort) : String(localized: .noUpcomingEvents))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        } else {
            if isSmall {
                SmallWidgetView(events: upcomingEvents)
            } else {
                MediumWidgetView(events: upcomingEvents)
            }
        }
    }

    private var upcomingEvents: [DTO.CalendarEvent] {
        entry.calendarEvents.filter { event in
            (event.endDate ?? event.startDate) > entry.date && event._type != .exam
        }
    }

    private var isSmall: Bool {
        family == .systemSmall
    }
}
