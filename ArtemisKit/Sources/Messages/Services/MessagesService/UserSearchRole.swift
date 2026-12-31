/// A group of people in a course that the search for users can be limited to. The raw value is the name on the server.
enum UserSearchRole: String, CaseIterable, Codable {
    case students
    case tutors
    case instructors
}
