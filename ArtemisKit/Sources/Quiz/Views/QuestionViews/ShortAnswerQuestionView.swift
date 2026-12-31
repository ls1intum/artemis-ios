//
//  ShortAnswerQuestionView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import DesignLibrary
import SharedModels
import SwiftUI

struct ShortAnswerQuestionView: View {
    @Environment(QuizViewModel.self) private var viewModel

    /// The server rejects a submission with a longer text.
    private static let maxTextLength = 255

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
        self.segments = Segment.create(question: questionWithSolution)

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
        ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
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
                TextField(String(localized: .shortAnswerInput("\(inputNumber(of: spot))")), text: textBinding(for: spot))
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
                        if viewModel.hasSubmitted, let isCorrect = viewModel.isCorrect(questionId: question.id, spotId: spot) {
                            Image(systemName: isCorrect ? "checkmark.circle" : "xmark.circle")
                                .symbolVariant(.fill)
                                .foregroundStyle(isCorrect ? .green : .red)
                                .padding(.trailing, .s)
                                .font(.title2)
                                .accessibilityLabel(Text(isCorrect ? .correct : .incorrect))
                        }
                    }
                if viewModel.hasSubmitted,
                   let solutions = solutions(for: spot),
                   viewModel.isCorrect(questionId: question.id, spotId: spot) != true {
                    GroupBox(String(localized: .solution) + ":") {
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

    /// Spot ids are server ids and can be large, so the field label uses the position among the inputs.
    private func inputNumber(of spot: Int64) -> Int {
        (segments.filter(\.isInput).firstIndex(of: .input(spot: spot)) ?? 0) + 1
    }

    private func solutions(for spot: Int64) -> [String]? {
        guard let mappings = questionWithSolution.correctMappings else { return nil }
        let solutions = mappings.filter { $0.spot?.id == spot }

        return solutions.compactMap(\.solution?.text)
    }

    private static func limited(_ text: String) -> String {
        var limited = text
        while limited.utf16.count > maxTextLength {
            limited.removeLast()
        }
        return limited
    }

    func textBinding(for spot: Int64) -> Binding<String> {
        Binding {
            textInputs.first {
                $0.spot?.id == spot
            }?.text ?? ""
        } set: { newValue in
            textInputs = textInputs.map {
                if $0.spot?.id == spot {
                    return .init(text: Self.limited(newValue), spot: $0.spot)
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

    static func create(question: DTO.ShortAnswerQuizQuestionWithSolution) -> [Segment] {
        ShortAnswerReviewPresentation(question: question, answer: nil).segments.compactMap { segment in
            switch segment {
            case .text(let text): return .text(text: text)
            case .answer(let answer): return answer.spotID.map { .input(spot: $0) }
            }
        }
    }
}
