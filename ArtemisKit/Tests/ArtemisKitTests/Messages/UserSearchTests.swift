import Common
import Foundation
import SharedModels
import XCTest
@testable import Messages

/// People are searched by name and role. The answers arrive in any order, and only the one for the current search is shown.
@MainActor
final class UserSearchTests: XCTestCase {
    private func user(_ id: Int64) -> ConversationUser {
        ConversationUser(id: id, name: "User \(id)", imageUrl: nil)
    }

    private func makeModel(_ answer: @escaping @MainActor (Set<UserSearchRole>) async -> [ConversationUser]) -> CreateChatViewModel {
        var service = MemberSearchService(calls: MemberSearchCalls())
        service.onUserSearch = answer
        return CreateChatViewModel(courseId: 1, messagesService: service)
    }

    func testOnlyTheChosenRolesAreSearched() async {
        var searched: [Set<UserSearchRole>] = []
        let model = makeModel { roles in
            searched.append(roles)
            return []
        }

        await model.loadUsers()
        model.setSearch(for: .students, isIncluded: false)
        await model.loadUsers()

        XCTAssertEqual(searched, [[.students, .tutors, .instructors], [.tutors, .instructors]])
    }

    func testTheLastRoleStaysChosen() {
        let model = makeModel { _ in [] }
        model.setSearch(for: .students, isIncluded: false)
        model.setSearch(for: .tutors, isIncluded: false)
        model.setSearch(for: .instructors, isIncluded: false)
        XCTAssertEqual(model.searchedRoles, [.instructors])
    }

    func testAnAnswerForEarlierRolesIsDropped() async {
        var model: CreateChatViewModel?
        let students = [user(1)]
        model = makeModel { _ in
            // The user changes the roles while the server answers.
            model?.setSearch(for: .students, isIncluded: false)
            return students
        }

        await model?.loadUsers()

        XCTAssertEqual(model?.searchResults.value?.map(\.id), [])
    }

    func testAShortTextEndsARunningSearch() async {
        var model: CreateChatViewModel?
        let found = [user(1)]
        model = makeModel { _ in
            model?.searchText = ""
            return found
        }
        model?.searchResults = .loading

        await model?.loadUsers()

        XCTAssertEqual(model?.searchResults.value?.map(\.id), [])
    }

    func testAChangedSearchIgnoresTheRunningOneAtOnce() async {
        var model: CreateChatViewModel?
        let old = [user(1)]
        let new = [user(2)]
        model = makeModel { roles in
            guard roles.contains(.students) else { return new }
            // The new search is only scheduled when the old one is answered.
            model?.setSearch(for: .students, isIncluded: false)
            return old
        }
        model?.searchText = "Lorem"

        await model?.loadUsers()

        XCTAssertNotEqual(model?.searchResults.value?.map(\.id), [1])
    }

    func testOnlyTheNewestOfTwoEqualSearchesIsShown() async {
        var model: CreateChatViewModel?
        var requests = 0
        let old = [user(1)]
        let new = [user(2)]
        model = makeModel { _ in
            requests += 1
            guard requests == 1 else { return new }
            // The same search is sent again and answered first.
            await model?.loadUsers()
            return old
        }

        await model?.loadUsers()

        XCTAssertEqual(model?.searchResults.value?.map(\.id), [2])
    }

    func testRequestNamesTheRolesOfTheServer() {
        let request = MessagesServiceImpl.SearchForUsersRequest(courseId: 1, searchText: "a & b", roles: [.instructors, .students])
        XCTAssertEqual(request.params, [URLQueryItem(name: "loginOrName", value: "a & b"), URLQueryItem(name: "roles", value: "students,instructors")])
    }

    func testAMemberIsShownWithTheHighestRole() {
        var member = user(1)
        XCTAssertNil(member.courseRole)
        member.isStudent = true
        XCTAssertEqual(member.courseRole, .user)
        member.isEditor = true
        XCTAssertEqual(member.courseRole, .tutor)
        member.isInstructor = true
        XCTAssertEqual(member.courseRole, .instructor)
    }
}
