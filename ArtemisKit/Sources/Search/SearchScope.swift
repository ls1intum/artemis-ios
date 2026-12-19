//
//  SearchScope.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 18.03.26.
//

import Foundation

enum SearchScope: Hashable, CaseIterable {
    case course, global

    var title: String {
        switch self {
        case .course: String(localized: .thisCourse)
        case .global: String(localized: .allCourses)
        }
    }
}
