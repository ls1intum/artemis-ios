import ArtemisMarkdown
import DesignLibrary
import Extensions
import Navigation
import SwiftUI
import UIKit
import UserStore

struct EditTextExerciseView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State var viewModel: EditTextExerciseViewModel
    @FocusState private var answerFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            let compactKeyboard = answerFocused && geometry.size.height < 260
            Group {
                if geometry.size.width >= 800, !dynamicTypeSize.isAccessibilitySize {
                    HStack(spacing: 0) {
                        assignment
                            .frame(width: min(geometry.size.width * 0.4, 440))
                        Divider()
                        editor(compactKeyboard: compactKeyboard)
                    }
                } else {
                    editor(compactKeyboard: compactKeyboard)
                }
            }
            .toolbar {
                if compactKeyboard {
                    ToolbarItem(placement: .primaryAction) { hideKeyboardButton }
                    ToolbarItem(placement: .primaryAction) { submitButton }
                }
            }
        }
        .navigationTitle(viewModel.context?.exercise.title ?? String(localized: .textExerciseAnswer))
        .navigationBarTitleDisplayMode(.inline)
        // The tab bar at the bottom takes the space for the answer. The one at the top of an iPad has to stay, as the bars
        // of the course are arranged around it.
        .toolbar(isTabBarAtTheTop ? .automatic : .hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    assignment
                        .navigationTitle(.textExerciseAssignment)
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label(.textExerciseAssignment, systemImage: "doc.text")
                }
            }
        }
        .task { await viewModel.load() }
        .onUserSessionChange {
            viewModel.validateSession()
        }
        .onChange(of: viewModel.canEdit) {
            if !viewModel.canEdit { answerFocused = false }
        }
        .onChange(of: scenePhase) {
            viewModel.validateSession()
        }
    }

    private var isTabBarAtTheTop: Bool {
        !BackToRootButton.isVisible(placement: .navBar, sizeClass: sizeClass, isPad: UIDevice.current.userInterfaceIdiom == .pad)
    }

    private func editor(compactKeyboard: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !compactKeyboard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(.textExerciseAnswer).font(.headline)
                    status
                    messages
                }
                .padding()
                Divider()
            }
            TextEditor(text: Binding(get: { viewModel.text }, set: { viewModel.updateText($0) }))
                .font(.body)
                .padding(.horizontal, 10)
                .focused($answerFocused)
                .disabled(!viewModel.canEdit)
                .accessibilityLabel(String(localized: .textExerciseAnswer))
                .accessibilityIdentifier("textExerciseAnswer")
                .overlay {
                    if viewModel.isLoading && !viewModel.canEdit { ProgressView() }
                }
            if !compactKeyboard {
                Divider()
                footer
            }
        }
        .background(Color(uiColor: .systemBackground))
    }

    @ViewBuilder private var status: some View {
        if viewModel.isSubmitting {
            ProgressView(String(localized: .submitSubmission))
        } else if !viewModel.hasUnsubmittedChanges, viewModel.submission?.submitted == true {
            Label(.textExerciseSubmitted, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else if viewModel.isDraftSaved {
            Label(.textExerciseLocalDraft, systemImage: "internaldrive")
                .foregroundStyle(.secondary)
        } else if viewModel.canEdit {
            Label(.textExerciseSavingDraft, systemImage: "internaldrive")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var messages: some View {
        if let error = viewModel.errorMessage {
            Text(error).font(.callout).foregroundStyle(.red)
            if viewModel.context == nil {
                Button(.textExerciseRetry) { Task { await viewModel.load() } }
                    .disabled(viewModel.isLoading)
            }
        }
        if let error = viewModel.draftError {
            Text(error).font(.callout).foregroundStyle(.red)
            if viewModel.canEdit {
                Button(.textExerciseSaveAgain, action: viewModel.retryDraftSave)
            } else {
                Button(.textExerciseRetry) { Task { await viewModel.load() } }
            }
        }
        if viewModel.hasConflict {
            NavigationLink {
                conflict
            } label: {
                Label(.textExerciseConflict, systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                    .font(.callout)
            }
        } else if viewModel.isOverLimit {
            Text(.textExerciseLimit).font(.callout).foregroundStyle(.red)
        } else if let context = viewModel.context, !context.isSubmissionOpen(at: .now) {
            Text(.textExerciseClosed).font(.callout).foregroundStyle(.secondary)
        } else if viewModel.hasUnsubmittedChanges, viewModel.submittedText != nil {
            Text(.textExerciseSubmittedWithDraft).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                copyButton
                footerHideKeyboardButton
                Spacer(minLength: 8)
                counter
                submitButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    counter
                    Spacer(minLength: 8)
                    footerHideKeyboardButton
                }
                HStack {
                    copyButton
                    Spacer(minLength: 8)
                    submitButton
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var copyButton: some View {
        Button {
            UIPasteboard.general.string = viewModel.text
        } label: {
            Label(.textExerciseCopyAnswer, systemImage: "doc.on.doc")
        }
        .labelStyle(.iconOnly)
        .frame(minWidth: 44, minHeight: 44)
        .disabled(viewModel.text.isEmpty)
    }

    /// Part of the footer rather than of the keyboard toolbar, which floats above the content and covered the submit button.
    @ViewBuilder private var footerHideKeyboardButton: some View {
        if answerFocused {
            hideKeyboardButton
        }
    }

    private var hideKeyboardButton: some View {
        Button {
            answerFocused = false
        } label: {
            Image(systemName: "keyboard.chevron.compact.down")
        }
        .accessibilityLabel(String(localized: .close))
        .frame(minWidth: 44, minHeight: 44)
    }

    private var counter: some View {
        Text("\(viewModel.characterCount.formatted()) / 30,000")
            .font(.caption.monospacedDigit())
            .foregroundStyle(viewModel.isOverLimit ? .red : .secondary)
            .accessibilityLabel("\(viewModel.characterCount) / 30000")
    }

    private var submitButton: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Button {
                answerFocused = false
                Task { await viewModel.submit() }
            } label: {
                Label(.submitSubmission, systemImage: "paperplane.fill")
                    .frame(minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.canSubmit)
            .accessibilityIdentifier("textExerciseSubmit")
        }
        // A spacer next to the button would otherwise get half of the free width and make its title wrap.
        .layoutPriority(1)
    }

    private var assignment: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(.textExerciseAssignment).font(.title2.bold())
                if let statement = viewModel.context?.exercise.problemStatement, !statement.isEmpty {
                    ArtemisMarkdownView(string: statement)
                } else {
                    Text(.textExerciseNoAssignment).foregroundStyle(.secondary)
                }
                Text(.textExerciseDraftExplanation).font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(Color(uiColor: .secondarySystemBackground))
    }

    private var conflict: some View {
        TextExerciseConflictView(viewModel: viewModel)
    }
}

private struct TextExerciseConflictView: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: EditTextExerciseViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(.textExerciseConflictExplanation)
                Text(.textExerciseServerAnswer).font(.headline)
                Text(viewModel.latestServerText).textSelection(.enabled)
                Divider()
                Text(.textExerciseAnswer).font(.headline)
                Text(viewModel.text).textSelection(.enabled)
                Button(.textExerciseKeepDraft) {
                    viewModel.keepDraft()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                Button(.textExerciseUseServer) {
                    viewModel.useServerAnswer()
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
        .navigationTitle(.textExerciseConflict)
        .navigationBarTitleDisplayMode(.inline)
    }
}
