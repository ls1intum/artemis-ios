import ArtemisMarkdown
import SwiftUI
import SharedModels
import DesignLibrary

public struct CourseRegistrationView: View {

    @State var viewModel: CourseRegistrationViewModel

    @Environment(\.dismiss) var dismiss

    public var body: some View {
        NavigationView {
            List {
                DataStateView(data: $viewModel.registrableCourses) {
                    await viewModel.loadCourses()
                } content: { registrableCourses in
                    if registrableCourses.isEmpty {
                        ContentUnavailableView(
                            String(localized: .courseRegistrationNoCourseAvailable),
                            systemImage: "graduationcap")
                    } else {
                        ForEach(registrableCourses) { semesterCourse in
                            Section(semesterCourse.title) {
                                ForEach(semesterCourse.courses) { course in
                                    CourseRegistrationListCell(viewModel: viewModel, course: course)
                                }
                            }
                        }
                    }
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .refreshable {
                await viewModel.loadCourses()
            }
            .task {
                await viewModel.loadCourses()
            }
            .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
            .loadingIndicator(isLoading: $viewModel.isLoading)
            .navigationTitle(.courseRegistrationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(.cancel) {
                        dismiss()
                    }
                }
            }
        }
    }
}

public extension CourseRegistrationView {
    init(successCompletion: @escaping () -> Void) {
        _viewModel = State(initialValue: CourseRegistrationViewModel(successCompletion: successCompletion))
    }
}

private struct CourseRegistrationListCell: View {
    let viewModel: CourseRegistrationViewModel

    @State private var showSignUpAlert = false
    @State private var confirmationMessage: ConfirmationMessage?
    @State private var isConfirmed = false

    let course: CourseForEnrollmentDTO

    var body: some View {
        VStack(alignment: .leading, spacing: .m) {
            Text(course.displayTitle)
                .font(.title2)

            if let description = course.description {
                Text(description)
                    .font(.caption)
            }

            if !course.listedPrerequisites.isEmpty {
                PrerequisiteList(prerequisites: course.listedPrerequisites)
            }

            HStack {
                Spacer()
                Button(.courseRegistrationRegisterButton, action: askForConfirmation)
                    .buttonStyle(ArtemisButton())
                Spacer()
            }
        }
        .padding(.m)
        .frame(maxWidth: .infinity)
        .cardModifier()
        .alert(String(localized: .courseRegistrationSignUpDialogMessage), isPresented: $showSignUpAlert, actions: {
            Button(.confirm, action: signUp)
            Button(.cancel, role: .cancel) {
                showSignUpAlert = false
            }
        })
        .sheet(item: $confirmationMessage, onDismiss: signUpIfConfirmed) { message in
            EnrollmentConfirmationView(courseTitle: course.displayTitle, message: message.markdown) {
                isConfirmed = true
            }
        }
    }

    private func askForConfirmation() {
        if let markdown = course.confirmationMessage {
            confirmationMessage = ConfirmationMessage(markdown: markdown)
        } else {
            showSignUpAlert = true
        }
    }

    /// Waits for the sheet to close, because an alert about a failure cannot be shown before.
    private func signUpIfConfirmed() {
        guard isConfirmed else {
            return
        }
        isConfirmed = false
        signUp()
    }

    private func signUp() {
        Task {
            await viewModel.signUpForCourse(course)
        }
    }
}

private struct PrerequisiteList: View {
    let prerequisites: [CoursePrerequisiteDTO]

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: .m) {
                ForEach(prerequisites) { prerequisite in
                    VStack(alignment: .leading, spacing: .s) {
                        if let title = prerequisite.shownTitle {
                            Text(title)
                                .font(.headline)
                        }
                        if let description = prerequisite.shownDescription {
                            ArtemisMarkdownView(string: description)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, .m)
        } label: {
            Text(.courseRegistrationPrerequisites)
        }
    }
}

private struct ConfirmationMessage: Identifiable {
    let markdown: String

    var id: String {
        markdown
    }
}

private struct EnrollmentConfirmationView: View {
    @Environment(\.dismiss) private var dismiss

    let courseTitle: String
    let message: String
    let confirm: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: .l) {
                    ArtemisMarkdownView(string: message)
                    Text(.courseRegistrationSignUpDialogMessage)
                        .bold()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentMargins(.l, for: .scrollContent)
            .navigationTitle(courseTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(.confirm) {
                        confirm()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    CourseRegistrationView(
        viewModel: CourseRegistrationViewModel(
            successCompletion: {},
            courseRegistrationService: CourseRegistrationServiceStub()))
}
