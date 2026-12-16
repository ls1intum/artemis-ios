//
//  ShortAnswerQuestionView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

struct ShortAnswerQuestionView: View {
    @Environment(QuizViewModel.self) private var viewModel

    let question: DTO.QuizQuestionTraining
    let questionWithSolution: DTO.ShortAnswerQuizQuestionWithSolution
    private let segments: [Segment]

    @State private var textInputs: [DTO.ShortAnswerSubmittedTextFromLiveClient]
    @FocusState private var focus: Segment?

    init(question: DTO.QuizQuestionTraining,
         questionWithSolution: DTO.ShortAnswerQuizQuestionWithSolution,
         previousAnswer: DTO.SubmittedAnswerFromLiveClient? = nil) {
        self.question = question
        self.questionWithSolution = questionWithSolution
        self.segments = question.isRated != nil
            ? Segment.createTraining(question: questionWithSolution)
            : Segment.create(from: questionWithSolution.text)

        let inputs = segments.filter(\.isInput)
        if let previousAnswer, case let .shortAnswer(answer) = previousAnswer, var texts = answer.submittedTexts {
            for input in inputs {
                // Ensure all spots have an initial text
                if case let .input(spot) = input, !texts.contains(where: { $0.spot?.id == spot }) {
                    texts.append(.init(text: "", spot: .init(id: spot)))
                }
            }
            _textInputs = State(initialValue: texts)
        } else {
            _textInputs = State(initialValue: inputs.map {
                if case let .input(spot) = $0 {
                    return .init(text: "", spot: .init(id: spot))
                } else {
                    return .init()
                }
            })
        }
    }

    var body: some View {
        ForEach(segments, id: \.self) { segment in
            switch segment {
            case .input(let spot):
                Group {
                    if viewModel.hasSubmitted {
                        let text = textBinding(for: spot).wrappedValue
                        Text(text.isEmpty ? "—" : text)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8).padding(.leading, 8).padding(.trailing, 40)
                            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 8))
                    } else {
                TextField(R.string.localizable.shortAnswerInput("\(inputNumber(of: spot))"), text: textBinding(for: spot))
                    .disabled(viewModel.locksAnswerEditing)
                    .focused($focus, equals: segment)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.next)
                    .onSubmit {
                        // Focus next text field
                        if let index = segments.firstIndex(of: segment) {
                            let next = segments.suffix(segments.count - index - 1)
                            focus = next.first(where: \.isInput)
                        }
                    }
                    }
                }
                    .overlay(alignment: .trailing) {
                        let text = textBinding(for: spot).wrappedValue
                        if viewModel.hasSubmitted, let solutions = solutions(for: spot) {
                            let isCorrect = solutions.contains(text)
                            Image(systemName: isCorrect ? "checkmark.circle" : "xmark.circle")
                                .symbolVariant(.fill)
                                .foregroundStyle(isCorrect ? .green : .red)
                                .padding(.trailing, .s)
                                .font(.title2)
                        }
                    }
                if viewModel.hasSubmitted,
                   let solutions = solutions(for: spot),
                   !solutions.contains(textBinding(for: spot).wrappedValue) {
                    GroupBox(R.string.localizable.solution() + ":") {
                        VStack(alignment: .leading) {
                            ForEach(solutions, id: \.self) { solution in
                                Text(solution)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            case .text(let text):
                QuizMarkdownText(text)
            }
        }
        .padding(.horizontal)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)

        SubmitAnswerButton(questionId: question.id, isRated: question.isRated, answer: answer)
    }

    private var answer: DTO.SubmittedAnswerFromLiveClient {
        .shortAnswer(.init(quizQuestion: .init(id: question.id), submittedTexts: textInputs, _type: .shortAnswer))
    }

    /// Spot ids are server ids in training and can be large, so the field label uses the position among the inputs.
    private func inputNumber(of spot: Int64) -> Int {
        (segments.filter(\.isInput).firstIndex(of: .input(spot: spot)) ?? 0) + 1
    }

    private func solutions(for spot: Int64) -> [String]? {
        guard let mappings = questionWithSolution.correctMappings else { return nil }
        let solutions = mappings.filter { $0.spot?.spotNr ?? -1 == spot }

        return solutions.compactMap(\.solution?.text)
    }

    func textBinding(for spot: Int64) -> Binding<String> {
        Binding {
            textInputs.first {
                $0.spot?.id == spot
            }?.text ?? ""
        } set: { newValue in
            textInputs = textInputs.map {
                if $0.spot?.id == spot {
                    return .init(text: newValue, spot: $0.spot)
                } else {
                    return $0
                }
            }
        }
    }
}

private enum Segment: Hashable {
    case text(text: String)
    case input(spot: Int64)

    var isInput: Bool {
        if case .input = self {
            return true
        } else {
            return false
        }
    }

    static func createTraining(question: DTO.ShortAnswerQuizQuestionWithSolution) -> [Segment] {
        ShortAnswerReviewPresentation(question: question, answer: nil).segments.compactMap { segment in
            switch segment {
            case .text(let text): return .text(text: text)
            case .answer(let answer): return answer.spotID.map { .input(spot: $0) }
            }
        }
    }

    static func create(from text: String?) -> [Segment] {
        guard let text else { return [] }

        let regex = #/\[-spot\s+(\d+)\]/#

        let textSegments = text.split(separator: regex, omittingEmptySubsequences: true)
        var matches = text.matches(of: regex).map { String($0.output.1) }

        var result: [Segment] = []

        for segment in textSegments {
            result.append(.text(text: String(segment)))
            if let match = matches.first {
                result.append(.input(spot: Int64(match) ?? 0))
                matches.removeFirst()
            }
        }

        return result
    }
}
