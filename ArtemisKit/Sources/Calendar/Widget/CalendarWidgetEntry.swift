//
//  CalendarWidgetEntry.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 29.04.26.
//

import SharedModels
import WidgetKit

public struct CalendarWidgetEntry: TimelineEntry {
    static let duePrefix = "Due: "

    public let date: Date
    let needsConfiguration: Bool
    let error: Bool
    let calendarEvents: [DTO.CalendarEvent]

    public init(date: Date, needsConfiguration: Bool, error: Bool = false, calendarEvents: [DTO.CalendarEvent] = []) {
        self.date = date
        self.needsConfiguration = needsConfiguration
        self.error = error
        self.calendarEvents = calendarEvents
    }

    var upcomingEvents: [DTO.CalendarEvent] {
        calendarEvents.filter { event in
            (event.endDate ?? event.startDate) > date && isRelevant(event)
        }
    }

    /// The release, start, due and assessment due dates of an exercise are events of the same type. The server tells them apart
    /// only by an English prefix in the title. A synchronized quiz is a single event from its start to its end, without a prefix.
    private func isRelevant(_ event: DTO.CalendarEvent) -> Bool {
        switch event._type {
        case .lecture, .tutorial:
            true
        case .exam:
            false
        case .quizExercise:
            event.title.hasPrefix(Self.duePrefix) || event.endDate != nil
        case .fileUploadExercise, .modelingExercise, .programmingExercise, .textExercise:
            event.title.hasPrefix(Self.duePrefix)
        }
    }
}
