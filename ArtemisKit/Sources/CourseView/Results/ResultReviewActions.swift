import DesignLibrary
import Foundation
import Quiz
import SharedModels
import SwiftUI

extension ResultReviewPage {
    func fileWork(_ document: ReviewDocument) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let file = document.submission.filePath {
                Label(URL(string: file)?.lastPathComponent ?? file, systemImage: "doc")
                    .font(.headline).textSelection(.enabled)
                if let previewURL {
                    QuickLookController(url: previewURL).frame(minHeight: 520)
                } else {
                    Button(.reviewOpenFile) { Task { await loadFile(file) } }
                        .buttonStyle(.borderedProminent).disabled(fileLoading)
                    if fileLoading { ProgressView() }
                    if let previewError { Text(previewError).foregroundStyle(.secondary) }
                }
            } else { unavailable(String(localized: .reviewSourceUnavailable)) }
        }
    }

    func programmingWork(_ document: ReviewDocument) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(.reviewAssessedCode).font(.title2.bold())
            if let commit = document.submission.commitHash {
                Text(commit).font(.caption.monospaced()).textSelection(.enabled)
            }
            if let commit = document.submission.commitHash {
                ReviewFileList(selection: sourceSelection) {
                    await loadFiles(commit: commit)
                } open: { file in
                    await loadSource(file)
                }
            }
            if let source = sourceSelection.loaded {
                Text(source.file).font(.headline).textSelection(.enabled)
                ReviewCodeText(text: source.text, location: sourceSelection.highlight(for: selectedFeedback.flatMap { index in
                    guard document.feedback.indices.contains(index),
                      let reference = document.feedback[index].sourceReference else { return nil }
                    return ReviewCodeLocation(reference: reference)
                }))
            } else { unavailable(String(localized: .reviewSelectCodeFeedback)) }
            if sourceSelection.loading { ProgressView() }
            if let sourceError = sourceSelection.error {
                if case ReviewError.notText = sourceError {
                    Text(.reviewNotText).foregroundStyle(.secondary)
                } else {
                    Text(String(localized: .reviewSourceUnavailable) + " " + ReviewError.message(for: sourceError)).foregroundStyle(.secondary)
                }
            }
            DisclosureGroup(String(localized: .reviewLogs)) {
                if let logs {
                    if logs.isEmpty { unavailable(String(localized: .reviewNoLogs)) }
                    ForEach(Array(logs.enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading, spacing: 4) {
                            if let time = entry.time { Text(time).font(.caption).foregroundStyle(.secondary) }
                            Text(entry.log ?? "").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    }
                } else {
                    Button(.reviewLoadLogs) { Task { await loadLogs() } }.disabled(logsLoading)
                    if logsLoading { ProgressView() }
                    if let logsError { Text(logsError).foregroundStyle(.secondary) }
                }
            }
        }
    }

    @ViewBuilder
    func quizWork(_ document: ReviewDocument) -> some View {
        switch document.quiz {
        case .afterQuizEnd(let participation):
            if let submission = participation.submissions?.first(where: { $0.id == Int64(reference.submissionID) }),
               let questions = participation.exercise?.quizQuestions {
                QuizResultReview(questions: questions, answers: submission.submittedAnswers ?? [])
            } else { unavailable(String(localized: .reviewSourceUnavailable)) }
        case .liveQuiz:
            unavailable(String(localized: .reviewQuizWithheld))
        default: unavailable(String(localized: .reviewSourceUnavailable))
        }
    }

    @MainActor
    func loadFile(_ path: String) async {
        let selected = reference
        let generation = self.generation
        fileLoading = true; previewError = nil
        defer { if self.generation == generation { fileLoading = false } }
        do {
            let data = try await service.getSubmittedFile(path: path)
            guard reference == selected, self.generation == generation else { return }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = URL(string: path)?.lastPathComponent ?? "submission"
            let url = directory.appendingPathComponent(name.isEmpty ? "submission" : name)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            guard reference == selected, self.generation == generation else { try? FileManager.default.removeItem(at: directory); return }
            previewURL = url
        } catch { handle(error, selected: selected, generation: generation) { previewError = $0 } }
    }

    @MainActor
    func loadFiles(commit: String) async {
        let selected = reference
        let generation = self.generation
        await sourceSelection.loadFiles(participationID: selected.participationID, commit: commit, service: service)
        guard self.generation == generation, reference == selected else { return }
        if let filesError = sourceSelection.filesError, case ReviewError.denied = filesError { clear(); error = String(localized: .reviewDenied) }
    }

    @MainActor
    func loadSource(_ name: String) async {
        guard let commit = document?.submission.commitHash else { sourceSelection.clear(); return }
        let selected = reference
        let generation = self.generation
        await sourceSelection.load(file: name, reference: selected, commit: commit, service: service)
        guard self.generation == generation, reference == selected else { return }
        if let sourceError = sourceSelection.error, case ReviewError.denied = sourceError { clear(); error = String(localized: .reviewDenied) }
    }

    @MainActor
    func loadLogs() async {
        let selected = reference
        let generation = self.generation
        logsLoading = true; logsError = nil
        defer { if self.generation == generation { logsLoading = false } }
        do {
            let loaded = try await service.getBuildLogs(participationId: selected.participationID, resultId: selected.resultID)
            guard reference == selected, self.generation == generation else { return }
            logs = loaded
        } catch { handle(error, selected: selected, generation: generation) { logsError = $0 } }
    }

    @MainActor
    func loadLong(_ index: Int) async {
        guard let document, document.feedback.indices.contains(index), let id = document.feedback[index].id else { return }
        let selected = reference
        let generation = self.generation
        longLoading.insert(index); longErrors.remove(index)
        defer { if self.generation == generation { longLoading.remove(index) } }
        do {
            let fullMessage = try await service.getLongFeedback(feedbackId: id)
            guard reference == selected, self.generation == generation, self.document?.feedback.indices.contains(index) == true else { return }
            self.document?.feedback[index].detailText = fullMessage
            self.document?.feedback[index].hasLongFeedbackText = false
        } catch { handle(error, selected: selected, generation: generation) { _ in longErrors.insert(index) } }
    }

    @MainActor
    func loadSolution() async {
        let selected = reference
        let generation = self.generation
        solutionLoading = true; solutionError = nil
        defer { if self.generation == generation { solutionLoading = false } }
        do {
            let loaded = try await service.getExampleSolution(exerciseId: selected.exerciseID)
            guard reference == selected, self.generation == generation else { return }
            solution = loaded
        } catch {
            // A solution can be independently withheld while the selected result remains available.
            guard reference == selected, self.generation == generation else { return }
            solutionError = String(localized: .reviewSolutionUnavailable)
        }
    }

    @MainActor
    func handle(_ error: Error, selected: ReviewReference, generation: UUID, display: (String) -> Void) {
        guard reference == selected, self.generation == generation else { return }
        if case ReviewError.denied = error { clear(); self.error = String(localized: .reviewDenied); return }
        display(ReviewError.message(for: error))
    }
}
