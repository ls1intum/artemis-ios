//
//  CodeOfConductViewModel.swift
//
//
//  Created by Nityananda Zbil on 28.10.23.
//

import Common
import SharedModels
import SwiftUI

@MainActor
@Observable
class CodeOfConductViewModel: BaseViewModel {

    let course: CourseForOverviewDTO
    let courseId: Int

    var codeOfConduct: DataState<String> = .loading
    var responsibleUsers: DataState<[ResponsibleUserDTO]> = .loading

    private let codeOfConductService: CodeOfConductService

    init(course: CourseForOverviewDTO, codeOfConductService: CodeOfConductService = CodeOfConductServiceFactory.shared) {
        self.course = course
        self.codeOfConductService = codeOfConductService
        self.courseId = course.id

        if let courseCodeOfConduct = course.courseInformationSharingMessagingCodeOfConduct, !courseCodeOfConduct.isEmpty {
            codeOfConduct = .done(response: courseCodeOfConduct)
        }

        super.init()
    }

    func getCodeOfConductInformation() async {
        isLoading = true
        // Get code of conduct if not done
        if case .loading = codeOfConduct {
            codeOfConduct = await codeOfConductService.getTemplate()
        }
        // Get responsible users
        responsibleUsers = await codeOfConductService.getResponsibleUsers(for: courseId)
        isLoading = false
        // Handle error
        switch (codeOfConduct, responsibleUsers) {
        case let (.failure(error), _), let (_, .failure(error)):
            presentError(userFacingError: error)
        default:
            break
        }
    }
}
