import Common
import Foundation
import SharedModels

/// The lectures of a course that the list shows under one heading, such as the current ones.
struct LectureGroup: Identifiable, Hashable, Comparable {
    static func < (lhs: LectureGroup, rhs: LectureGroup) -> Bool {
        lhs.type < rhs.type
    }

    var id: Int {
        type.hashValue
    }

    let type: GroupType
    var lectures: [Lecture]

    static func groups(of lectures: [Lecture], at now: Date) -> [LectureGroup] {
        let lecturesByType = Dictionary(grouping: lectures) { GroupType(of: $0, at: now) }
        let groups = lecturesByType.map { type, lectures in
            let sorted = lectures.sorted {
                if let lhsDate = $0.endDate ?? $0.startDate,
                   let rhsDate = $1.endDate ?? $1.startDate {
                    return lhsDate > rhsDate
                }
                let lhs = $0.title?.lowercased() ?? ""
                let rhs = $1.title?.lowercased() ?? ""
                return lhs < rhs
            }
            return LectureGroup(type: type, lectures: sorted)
        }
        return groups.sorted(by: <)
    }

    var weeklyLectures: [WeeklyLecture] {
        let lecturesByWeek = Dictionary(grouping: lectures) { lecture in
            let date = lecture.endDate ?? lecture.startDate
            // The week around New Year belongs to one year only, which can differ from the calendar year of the date.
            return WeeklyLectureId(week: date.map { Calendar.current.component(.weekOfYear, from: $0) },
                                   year: date.map { Calendar.current.component(.yearForWeekOfYear, from: $0) })
        }
        let weeklyLectures = lecturesByWeek.map { week, lectures in
            WeeklyLecture(id: week, lectures: lectures)
        }
        return weeklyLectures.sorted {
            let lhs = $0.id.startOfWeek ?? .distantFuture
            let rhs = $1.id.startOfWeek ?? .distantFuture
            return lhs > rhs
        }
    }
}

extension LectureGroup {
    enum GroupType: Hashable, Comparable {
        case future, current, past, noDate

        /// A lecture without an end counts as current for a week after its start, as in the web client.
        init(of lecture: Lecture, at now: Date) {
            if let start = lecture.startDate, start > now {
                self = .future
                return
            }
            let assumedEnd = lecture.startDate.flatMap { Calendar.current.date(byAdding: .day, value: 7, to: $0) }
            guard let end = lecture.endDate ?? assumedEnd else {
                self = .noDate
                return
            }
            self = end < now ? .past : .current
        }

        var description: String {
            return switch self {
            case .noDate:
                String(localized: .noDateAssociated)
            case .past:
                String(localized: .past)
            case .current:
                String(localized: .current)
            case .future:
                String(localized: .future)
            }
        }
    }
}

struct WeeklyLecture: Identifiable, Hashable {
    let id: WeeklyLectureId
    var lectures: [Lecture]
}

struct WeeklyLectureId: Hashable, Identifiable {
    let week: Int?
    /// The year that the week is counted in.
    let year: Int?

    var id: String {
        guard let week, let year else {
            return "undefined"
        }
        return "\(week)/\(year)"
    }

    var description: String {
        guard let startOfWeek, let endOfWeek else {
            return String(localized: .noDateAssociated)
        }
        return "\(startOfWeek.dateOnly) - \(endOfWeek.dateOnly)"
    }

    var startOfWeek: Date? {
        guard let week, let year else {
            return nil
        }

        var dateComponents = DateComponents()
        dateComponents.yearForWeekOfYear = year
        dateComponents.weekOfYear = week
        dateComponents.weekday = Calendar.current.firstWeekday
        return Calendar.current.date(from: dateComponents)
    }

    var endOfWeek: Date? {
        guard let startOfWeek else {
            return nil
        }
        return Calendar.current.date(byAdding: .day, value: 6, to: startOfWeek)
    }
}
