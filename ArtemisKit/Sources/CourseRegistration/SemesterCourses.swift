import Foundation
import SharedModels

struct SemesterCourses: Identifiable {
    /// Empty for the courses without a semester.
    let semester: String
    let courses: [CourseForEnrollmentDTO]

    var id: String {
        semester
    }

    var title: String {
        semester.isEmpty ? String(localized: .courseRegistrationNoSemester) : semester
    }

    /// The newest semester comes first, then the ones with another name than "WS25/26" or "SS25", and last the courses
    /// without a semester. The courses of a semester are sorted by title.
    static func grouping(_ courses: [CourseForEnrollmentDTO]) -> [SemesterCourses] {
        let semesters = Dictionary(grouping: courses) { course in
            (course.semester ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return semesters
            .map { semester, courses in
                SemesterCourses(semester: semester, courses: courses.sorted {
                    $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
                })
            }
            .sorted { $0.isShown(before: $1) }
    }

    private func isShown(before other: SemesterCourses) -> Bool {
        if semester.isEmpty || other.semester.isEmpty {
            return !semester.isEmpty
        }
        switch (halfYear, other.halfYear) {
        case let (halfYear?, otherHalfYear?) where halfYear != otherHalfYear:
            return halfYear > otherHalfYear
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        default:
            return semester.localizedStandardCompare(other.semester) == .orderedAscending
        }
    }

    /// Counts the semesters. The winter semester starts after the summer semester of the same year.
    private var halfYear: Int? {
        guard let match = semester.wholeMatch(of: #/(?<season>WS|SS)\s*(?:20)?(?<year>\d{2})(?:/(?:20)?\d{2})?/#.ignoresCase()),
              let year = Int(match.year) else {
            return nil
        }
        return year * 2 + (match.season.uppercased() == "WS" ? 1 : 0)
    }
}

extension CourseForEnrollmentDTO {
    /// The title, or a placeholder for a course without one.
    var displayTitle: String {
        guard let title, !title.allSatisfy(\.isWhitespace) else {
            return String(localized: .courseRegistrationCourseWithoutTitle)
        }
        return title
    }

    /// The description in Markdown. Some instructors indent all of it, which Markdown would show as code, so the
    /// indentation that every line has is removed.
    var shownDescription: String? {
        guard let description else {
            return nil
        }
        let lines = description.split(separator: "\n", omittingEmptySubsequences: false)
        let indentations = lines
            .filter { !$0.allSatisfy(\.isWhitespace) }
            .map { $0.prefix(while: { $0 == " " }).count }
        guard let indentation = indentations.min() else {
            return nil
        }
        return lines
            .map { $0.allSatisfy(\.isWhitespace) ? "" : $0.dropFirst(indentation) }
            .joined(separator: "\n")
    }

    /// The prerequisites that say something, which are the ones with a title or a description.
    var listedPrerequisites: [CoursePrerequisiteDTO] {
        (prerequisites ?? []).filter { $0.shownTitle != nil || $0.shownDescription != nil }
    }

    /// What the instructors want to be confirmed, in Markdown.
    var confirmationMessage: String? {
        guard let enrollmentConfirmationMessage, !enrollmentConfirmationMessage.allSatisfy(\.isWhitespace) else {
            return nil
        }
        return enrollmentConfirmationMessage
    }
}

extension CoursePrerequisiteDTO {
    var shownTitle: String? {
        title.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
    }

    var shownDescription: String? {
        description.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
    }
}
