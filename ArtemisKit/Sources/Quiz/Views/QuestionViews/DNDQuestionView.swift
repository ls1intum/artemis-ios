//
//  DNDQuestionView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.06.26.
//

import DesignLibrary
import Extensions
import SharedModels
import SwiftUI

extension DTO.DragAndDropQuizQuestionWithSolution: WithImage {}

struct DNDQuestionView: View {
    @Environment(QuizViewModel.self) private var viewModel
    let question: DTO.QuizQuestionTraining
    let questionWithAnswer: DTO.DragAndDropQuizQuestionWithSolution

    @State private var mappings: [DTO.DragAndDropMappingFromLiveClient]
    @State private var showsSampleSolution = false
    @State private var isPictureLoaded = false

    /// The correct items, as soon as the server has sent them.
    private var sampleSolution: [DTO.DragAndDropMappingFromLiveClient]? {
        guard viewModel.hasSubmitted else {
            return nil
        }
        return QuizDropEvaluation.sampleSolution(locations: questionWithAnswer.dropLocations ?? [],
                                                 correctMappings: questionWithAnswer.correctMappings)
    }

    var backgroundImage: URL? {
        questionWithAnswer.image(for: \.backgroundFilePath)
    }

    init(question: DTO.QuizQuestionTraining,
         questionWithAnswer: DTO.DragAndDropQuizQuestionWithSolution,
         previousAnswer: DTO.SubmittedAnswerFromLiveClient? = nil) {
        self.question = question
        self.questionWithAnswer = questionWithAnswer
        if let previousAnswer, case let .dragAndDrop(answer) = previousAnswer, var maps = answer.mappings {
            let mappedLocations = maps.compactMap(\.dropLocation).map(\.id)
            // Ensure all drop locations have a mapping to update!
            for location in questionWithAnswer.dropLocations ?? [] where !mappedLocations.contains(location.id) {
                maps.append(.init(dragItem: nil, dropLocation: .init(id: location.id)))
            }
            _mappings = State(initialValue: maps)
        } else {
            _mappings = State(initialValue: (questionWithAnswer.dropLocations ?? []).map {
                .init(dragItem: nil, dropLocation: .init(id: $0.id))
            })
        }
    }

    var body: some View {
        if let text = questionWithAnswer.text {
            QuizMarkdownText(text)
                .padding(.horizontal)
        }

        ArtemisAsyncImage(imageURL: backgroundImage, onSuccess: { _ in isPictureLoaded = true }) {
            Text(.failedToLoadImage)
        }
        .scaledToFit()
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        // Without the picture, VoiceOver reads that it is loading or that it could not be loaded.
        .accessibilityLabel(Text(.questionPicture), isEnabled: isPictureLoaded)
        // The picture is the question, so it is read before the fields on it.
        .accessibilitySortPriority(1)
        .overlay {
            if showsSampleSolution, let sampleSolution {
                DNDDropLocations(mappings: .constant(sampleSolution), question: questionWithAnswer)
            } else {
                DNDDropLocations(mappings: $mappings, question: questionWithAnswer)
            }
        }
        .accessibilityElement(children: .contain)

        if sampleSolution != nil {
            Button(showsSampleSolution ? .hideSampleSolution : .showSampleSolution,
                   systemImage: showsSampleSolution ? "eye.slash" : "eye") {
                showsSampleSolution.toggle()
            }
            .buttonStyle(.bordered)
            .padding(.horizontal)
        }

        if viewModel is QuizTrainingViewModel, !viewModel.hasSubmitted {
            TrainingDropAnswers(question: questionWithAnswer, mappings: $mappings)
                .padding(.horizontal)
        }

        if !viewModel.hasSubmitted {
            Text(viewModel is QuizTrainingViewModel
                 ? String(localized: .trainingDndInfo)
                 : String(localized: .dndInfo))
                .font(.caption)
                .padding(.horizontal)
        }

        SubmitAnswerButton(questionId: question.id, isRated: question.isRated, answer: answer)
    }

    var answer: DTO.SubmittedAnswerFromLiveClient {
        .dragAndDrop(.init(quizQuestion: .init(id: question.id), mappings: mappings, _type: .dragAndDrop))
    }
}

struct DNDDropLocations: View {
    @Binding var mappings: [DTO.DragAndDropMappingFromLiveClient]

    let question: DTO.DragAndDropQuizQuestionWithSolution

    var body: some View {
        if let dropLocations = question.dropLocations,
           let dragItems = question.dragItems {
            GeometryReader { geo in
                ForEach(Array(dropLocations.enumerated()), id: \.element.id) { index, location in
                    DropLocation(questionId: question.id,
                                 number: index + 1,
                                 dragItems: dragItems,
                                 location: location,
                                 scaleX: geo.size.width,
                                 scaleY: geo.size.height,
                                 mappings: $mappings,
                                 correctMappings: question.correctMappings)
                }
            }
        }
    }
}

struct DropLocation: View {
    @Environment(QuizViewModel.self) private var viewModel

    let questionId: Int64?
    let number: Int
    let dragItems: [DTO.DragItem]
    let location: DTO.DropLocation
    let scaleX: CGFloat
    let scaleY: CGFloat

    @State private var selected = false
    @Binding var mappings: [DTO.DragAndDropMappingFromLiveClient]
    let correctMappings: [DTO.DragAndDropMapping]?

    var body: some View {
        // Positions are scaled from 0...200
        let startX = (location.posX ?? 0) / 200 * scaleX
        let startY = (location.posY ?? 0) / 200 * scaleY
        let width = (location.width ?? 0) / 200 * scaleX
        let height = (location.height ?? 0) / 200 * scaleY

        Group {
            if viewModel.hasSubmitted {
                locationContent(width: width, height: height)
                    .foregroundStyle(.primary)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(selectedItem != nil ? .isSelected : [])
            } else {
                Button {
                    if mappings.first(where: { $0.dropLocation?.id == location.id })?.dragItem?.id == nil {
                        selected = true
                    } else {
                        updateMapping(selectedRef: nil)
                    }
                } label: { locationContent(width: width, height: height) }
                .disabled(viewModel.locksAnswerEditing)
            }
        }
        .accessibilityLabel(Text(.trainingDropTarget(number)))
        .accessibilityValue(selectedItem.map { Text($0.text ?? String(localized: .dragItemPicture)) } ?? Text(.dropTargetEmpty))
        .accessibilityHint(Text(selectedItem == nil ? .dropTargetSelectHint : .dropTargetRemoveHint), isEnabled: !viewModel.hasSubmitted)
        .popover(isPresented: $selected, attachmentAnchor: .point(.bottom), arrowEdge: .top) {
            DragItemPicker(questionId: questionId,
                           items: unusedItems,
                           onSelect: updateMapping(selectedRef:))
                .presentationCompactAdaptation(.popover)
        }
        .frame(width: width, height: height)
        .position(x: startX + width / 2,
                  y: startY + height / 2)
    }

    private func locationContent(width: CGFloat, height: CGFloat) -> some View {
            Rectangle()
                .strokeBorder(style: .init(dash: [5]))
                .background {
                    if viewModel.hasSubmitted, let isCorrect {
                        isCorrect ? Color.green : Color.red
                    } else {
                        Color.blue.opacity(selected ? 0.5 : 0.05)
                    }
                }
                .animation(.default, value: selected)
                .frame(width: width, height: height)
                .overlay {
                    if let selectedItem {
                        DragItemView(questionId: questionId, item: selectedItem)
                    }
                }
    }

    var isCorrect: Bool? {
        QuizDropEvaluation.correct(locationID: location.id, selectedItemID: selectedItem?.id, correctMappings: correctMappings)
    }

    var selectedItem: DTO.DragItem? {
        guard let itemId = mappings.first(where: {
            $0.dropLocation?.id == location.id
        })?.dragItem?.id else {
            return nil
        }
        return dragItems.first(where: { $0.id == itemId })
    }

    var unusedItems: [DTO.DragItem] {
        dragItems.filter {
            !mappings.map(\.dragItem?.id).contains($0.id)
        }
    }

    func updateMapping(selectedRef: Int64?) {
        mappings = mappings.map {
            if $0.dragItem?.id == selectedRef && $0.dropLocation?.id == location.id {
                return $0 // Nothing changed
            }
            if $0.dragItem?.id == selectedRef {
                // Unselect old one
                var new = $0
                new.dragItem = nil
                return new
            }
            if $0.dropLocation?.id == location.id {
                // Select new one
                var new = $0
                new.dragItem = .init(id: selectedRef)
                return new
            }
            return $0
        }
        selected = false
    }
}

enum QuizDropEvaluation {
    static func correct(locationID: Int64?, selectedItemID: Int64?, correctMappings: [DTO.DragAndDropMapping]?) -> Bool? {
        guard let correctMappings else { return nil }
        let valid = correctMappings.filter { $0.dropLocation?.id == locationID }
        guard let selectedItemID else { return valid.isEmpty }
        return valid.contains { $0.dragItem?.id == selectedItemID }
    }

    /// One correct item for each location, or nil without a solution. Several items can be correct for a location, and an
    /// item can only be placed once, so an item moves to another location when it is the only one for a later location.
    static func sampleSolution(locations: [DTO.DropLocation],
                               correctMappings: [DTO.DragAndDropMapping]?) -> [DTO.DragAndDropMappingFromLiveClient]? {
        guard let correctMappings, !correctMappings.isEmpty else { return nil }
        let candidates = locations.map { location in
            correctMappings.filter { $0.dropLocation?.id == location.id }.compactMap { $0.dragItem?.id }
        }
        var locationOfItem: [Int64: Int] = [:]
        func place(_ location: Int, tried: inout Set<Int64>) -> Bool {
            for item in candidates[location] where tried.insert(item).inserted {
                if let other = locationOfItem[item], !place(other, tried: &tried) {
                    continue
                }
                locationOfItem[item] = location
                return true
            }
            return false
        }
        for location in locations.indices {
            var tried = Set<Int64>()
            _ = place(location, tried: &tried)
        }
        let itemOfLocation = Dictionary(uniqueKeysWithValues: locationOfItem.map { ($0.value, $0.key) })
        return locations.indices.map { index in
            .init(dragItem: itemOfLocation[index].map { .init(id: $0) }, dropLocation: .init(id: locations[index].id))
        }
    }
}
