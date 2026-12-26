//
//  MessagesTabView.swift
//
//
//  Created by Nityananda Zbil on 26.10.23.
//

import APIClient
import Common
import DesignLibrary
import Notifications
import SharedModels
import SwiftUI
import Extensions

public struct MessagesTabView: View {

    @LazyViewModel private var viewModel: MessagesTabViewModel

    private let codeOfConductService: CodeOfConductService

    public init(course: CourseForOverviewDTO) {
        self.init(course: course, codeOfConductService: CodeOfConductServiceFactory.shared)
    }

    init(course: CourseForOverviewDTO, codeOfConductService: CodeOfConductService) {
        self._viewModel = LazyViewModel(wrappedValue: MessagesTabViewModel(course: course, codeOfConductService: codeOfConductService))
        self.codeOfConductService = codeOfConductService
    }

    public var body: some View {
        // Unlike a group, the stack does not start the task again when the agreement replaces its content.
        ZStack {
            if viewModel.codeOfConductAgreement.value == true {
                MessagesAvailableView(course: viewModel.course)
            } else {
                // The messages bring their own navigation bar. Without them, this one leads back to the dashboard.
                NavigationStack {
                    codeOfConduct
                        .courseToolbar()
                }
            }
        }
        .task {
            await viewModel.getCodeOfConductInformation()
        }
    }

    private var codeOfConduct: some View {
        DataStateView(data: $viewModel.codeOfConductAgreement) {
            await viewModel.getCodeOfConductInformation()
        } content: { agreement in
            if !agreement {
                ScrollView {
                    CodeOfConductView(course: viewModel.course, codeOfConductService: codeOfConductService)
                    HStack {
                        Spacer()
                        Button {
                            Task {
                                await viewModel.acceptCodeOfConduct()
                            }
                        } label: {
                            Text(.acceptCodeOfConductButtonLabel)
                        }
                        .buttonStyle(ArtemisButton())
                        Spacer()
                    }
                }
                .contentMargins(.l, for: .scrollContent)
            }
        }
    }
}
