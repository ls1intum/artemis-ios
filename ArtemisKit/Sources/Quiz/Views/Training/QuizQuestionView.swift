import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

struct QuizQuestionView: View {
    @Environment(QuizTrainingViewModel.self) private var viewModel
    let question: DTO.QuizQuestionTraining

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: .l) {
                header
                questionBody
                if viewModel.phase == .uncertain {
                    VStack(alignment: .leading, spacing: .s) {
                        Label(R.string.localizable.trainingUncertainTitle(), systemImage: "exclamationmark.triangle")
                            .font(.headline)
                        Text(R.string.localizable.trainingUncertainInfo())
                    }
                    .padding(.horizontal)
                    .accessibilityElement(children: .combine)
                }
                if viewModel.hasSubmitted {
                    evaluation
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.vertical)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            if viewModel.phase == .uncertain {
                ToolbarItem(placement: .bottomBar) {
                    Button(R.string.localizable.trainingUncertainRetry()) { Task { await viewModel.retrySubmission() } }
                        .buttonStyle(.glassProminent)
                }
            } else if viewModel.hasSubmitted {
                ToolbarItem(placement: .bottomBar) {
                    Button(R.string.localizable.nextQuestion()) { Task { await viewModel.advance() } }
                        .buttonStyle(.glassProminent)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: .s) {
            Text(R.string.localizable.trainingAnsweredCount(viewModel.confirmedCount))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(alignment: .top) {
                if let title {
                    Text(title)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let hint {
                    HintButton(hint: hint)
                }
            }
            Text(question.isRated == true ? R.string.localizable.trainingRated() : R.string.localizable.trainingPractice())
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }

    private var evaluation: some View {
        VStack(alignment: .leading, spacing: .s) {
            if let score = viewModel.currentScore {
                Text(R.string.localizable.trainingScore(viewModel.formattedPoints(score.reached),
                                                        viewModel.formattedPoints(score.total)))
                    .font(.headline)
                    .monospacedDigit()
            } else {
                Text(R.string.localizable.trainingScoreUnknown())
                    .foregroundStyle(.secondary)
            }
            if let explanation = QuizReviewQuestionContent(question.quizQuestionWithSolutionDTO).explanation, !explanation.isEmpty {
                Text(R.string.localizable.explanation())
                    .font(.headline)
                QuizMarkdownText(explanation)
            }
        }
        .padding(.horizontal)
    }

    @ViewBuilder private var questionBody: some View {
        if TrainingProjection.canAnswer(question) {
            switch question.quizQuestionWithSolutionDTO {
            case .multipleChoice(let mc):
                MCQuestionView(question: question, questionWithAnswer: mc, previousAnswer: viewModel.presentation?.answer)
            case .dragAndDrop(let dnd):
                DNDQuestionView(question: question, questionWithAnswer: dnd, previousAnswer: viewModel.presentation?.answer)
            case .shortAnswer(let sa):
                if let result = viewModel.presentation?.shortAnswer {
                    ShortAnswerResultReview(presentation: .init(question: sa, answer: result))
                } else {
                    ShortAnswerQuestionView(question: question, questionWithSolution: sa,
                                            previousAnswer: viewModel.presentation?.answer)
                }
            }
        } else {
            Text(R.string.localizable.trainingUnsupported())
                .padding(.horizontal)
            if viewModel.phase == .answering {
                Button(R.string.localizable.skip()) { Task { await viewModel.skip() } }
                    .padding(.horizontal)
            }
        }
    }

    private var hint: String? {
        switch question.quizQuestionWithSolutionDTO {
        case .multipleChoice(let value): value.hint
        case .dragAndDrop(let value): value.hint
        case .shortAnswer(let value): value.hint
        }
    }

    private var title: String? {
        switch question.quizQuestionWithSolutionDTO {
        case .multipleChoice(let value): value.title
        case .dragAndDrop(let value): value.title
        case .shortAnswer(let value): value.title
        }
    }
}
