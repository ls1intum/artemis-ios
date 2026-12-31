//
//  QuizView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.07.26.
//

import DesignLibrary
import SharedModels
import SwiftUI

struct QuizView: View {
    @Environment(QuizParticipationViewModel.self) private var viewModel
    let startTime: Date?
    let endTime: Date?
    var questionsWithoutSolution: [DTO.QuizQuestionWithoutSolution]?
    var questionsWithSolution: [DTO.QuizQuestionWithSolution]?

    var body: some View {
        @Bindable var viewModel = viewModel
        VStack(spacing: 0) {
            if let startTime, let endTime {
                let showBar = endTime > .now && !viewModel.hasSubmitted
                ProgressView(timerInterval: startTime...endTime, countsDown: false)
                    .labelsHidden()
                    .containerRelativeFrame(.horizontal)
                    .onAppear {
                        viewModel.registerSubmit(at: endTime)
                    }
                    .accessibilityRepresentation {
                        // The representation replaces the view, so hiding the view would not hide it.
                        if showBar {
                            LabeledContent {
                                Text(timerInterval: startTime...endTime)
                            } label: {
                                Text(.remainingTime)
                            }
                        }
                    }
                    .opacity(showBar ? 1 : 0)
                // Only hiding instead of removing, otherwise causes visual bug cutting off question titles
            }
            let questions = questionsWithSolution ?? questionsWithoutSolution?.compactMap { $0.asQuestionWithSolution() } ?? []
            TabView(selection: $viewModel.selectedQuestion) {
                if questionsWithSolution == nil, questions.count != questionsWithoutSolution?.count ?? 0 {
                    Text(.unsupportedQuestionsWarning)
                } else {
                    QuizQuestionViews(questions: questions)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .disabled(viewModel.isSubmitting)
        }
        .ignoresSafeArea(edges: .bottom)
        .onAppear {
            viewModel.startAutoSave()
        }
    }
}

private struct QuizTotalScore: View {
    @Environment(QuizParticipationViewModel.self) private var viewModel
    let questions: [DTO.QuizQuestionWithSolution]

    var body: some View {
        let points = questions.compactMap(\.points)
        if points.count == questions.count, let score = viewModel.totalScore(questionIds: questions.map(\.id)) {
            Text(.quizTotalScore(score.formatted(), points.reduce(0, +).formatted()))
                .font(.headline)
                .padding(.horizontal)
        }
    }
}

private struct QuizQuestionViews: View {
    @Environment(QuizParticipationViewModel.self) private var viewModel
    let questions: [DTO.QuizQuestionWithSolution]

    var body: some View {
        ForEach(questions.enumerated(), id: \.0) { index, question in
            ScrollView {
                VStack(alignment: .leading) {
                    // Part of the page, because a new view above the pages would move them below it.
                    QuizTotalScore(questions: questions)

                    let title = switch question {
                    case .dragAndDrop(let question): question.title
                    case .multipleChoice(let question): question.title
                    case .shortAnswer(let question): question.title
                    }
                    let hint = switch question {
                    case .dragAndDrop(let question): question.hint
                    case .multipleChoice(let question): question.hint
                    case .shortAnswer(let question): question.hint
                    }

                    HStack {
                        if let title {
                            Text(title)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let hint {
                            HintButton(hint: hint)
                        }
                    }
                    .font(.title)
                    .padding(.horizontal)

                    // After the evaluation, the toolbar shows them together with the score.
                    if let points = question.points, viewModel.score(questionId: question.id) == nil {
                        Text(.questionPoints(points.formatted()))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    }

                    switch question {
                    case .dragAndDrop(let dndQuestion):
                        DNDQuestionView(question: .init(quizQuestionWithSolutionDTO: .dragAndDrop(dndQuestion),
                                                        id: dndQuestion.id),
                                        questionWithAnswer: dndQuestion,
                                        previousAnswer: viewModel.getAnswer(for: dndQuestion.id))
                    case .multipleChoice(let mcQuestion):
                        MCQuestionView(question: .init(quizQuestionWithSolutionDTO: .multipleChoice(mcQuestion),
                                                       id: mcQuestion.id),
                                       questionWithAnswer: mcQuestion,
                                       previousAnswer: viewModel.getAnswer(for: mcQuestion.id))
                    case .shortAnswer(let saQuestion):
                        ShortAnswerQuestionView(question: .init(quizQuestionWithSolutionDTO: .shortAnswer(saQuestion),
                                                                id: saQuestion.id),
                                                questionWithSolution: saQuestion,
                                                previousAnswer: viewModel.getAnswer(for: saQuestion.id))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentMargins(.top, .m, for: .scrollContent)
            .contentMargins(.bottom, .l, for: .scrollContent)
            .contentMargins(.bottom, .l, for: .scrollIndicators)
            .tag(index)
            // Prevent manual swiping between questions
            .gesture(DragGesture())
            .toolbar {
                if let score = viewModel.score(questionId: question.id),
                   let total = question.points {
                    ToolbarItem(placement: .topBarTrailing) {
                        let percent = score / total
                        Button {
                            // This needs to be a button, otherwise .tint has no effect
                        } label: {
                            Text("\(score.formatted(.number)) / \(total.formatted(.number))")
                                .padding(.horizontal, .s)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(percent > 0.8 ? .green : percent > 0.4 ? .yellow : .red)
                    }
                }
            }
        }
    }
}
