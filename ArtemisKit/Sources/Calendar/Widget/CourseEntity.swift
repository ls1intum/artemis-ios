//
//  Course.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 29.04.26.
//

import APIClient
import AppIntents
import Common
import SharedModels
import SharedServices

public struct Course: AppEntity {
    public let id: Int
    let name: String

    // A literal key for the same reason as in `CalendarCourseConfigurationIntent`.
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("calendarIntentCourse", defaultValue: "Course"))
    public static let defaultQuery = CourseQuery()

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

public struct CourseQuery: EntityQuery {
    public init() {}

    public func entities(for identifiers: [Course.ID]) async throws -> [Course] {
        do {
            return try await suggestedEntities().filter { identifiers.contains($0.id) }
        } catch {
            // Fallback: If loading courses fails, use same id and a sensible name to display
            return identifiers.map { Course(id: $0, name: String(localized: .widgetSelectedCourse)) }
        }
    }

    public func suggestedEntities() async throws -> [Course] {

        APIClient.setupCurrentJWT()

        let coursesInfo = await CourseServiceFactory.shared.getCourses()
        switch coursesInfo {
        case .done(let info):
            return (info.courses ?? []).map {
                Course(id: $0.id, name: $0.course.title ?? "" )
            }
        case .failure(let error):
            throw error
        default:
            throw URLError(.fileDoesNotExist)
        }
    }
}
