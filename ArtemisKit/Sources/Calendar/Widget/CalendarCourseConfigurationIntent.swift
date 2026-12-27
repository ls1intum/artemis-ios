//
//  CalendarCourseConfigurationIntent.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 29.04.26.
//

import AppIntents
import WidgetKit

public struct CalendarCourseConfigurationIntent: WidgetConfigurationIntent {
    // App Intents reads titles at build time and accepts only literals. The system looks the keys up in the catalog of the widget extension.
    public static let title = LocalizedStringResource("calendarIntentTitle", defaultValue: "Select course")

    @Parameter(title: LocalizedStringResource("calendarIntentCourse", defaultValue: "Course"))
    var course: Course?

    public init() {}
}
