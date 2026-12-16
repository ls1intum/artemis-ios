//
//  IrisMessageRow.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 28.09.26.
//

import ArtemisMarkdown
import DesignLibrary
import Navigation
import RswiftResources
import SwiftUI

struct IrisMessageRow: View {
    let message: IrisMessageResponseDTO
    let courseId: Int
    let viewModel: IrisChatViewModel

    private var isUser: Bool {
        message.sender == .user
    }

    private var isCtxSwap: Bool {
        message.sender == .ctxswap
    }

    private var isCommand: Bool {
        message.sender == .command
    }

    var body: some View {
        let items = message.displayItems
        if isCtxSwap {
            if let contextSwitch = message.contextSwitch {
                IrisContextSwitchDivider(info: contextSwitch, courseId: courseId)
            }
        } else if items.isEmpty {
            // Nothing to show, for example a marker or quiz this app cannot render. No empty row.
            EmptyView()
        } else if isUser {
            HStack {
                Spacer()
                VStack(alignment: .trailing, spacing: .s) {
                    ForEach(items) { item in
                        if case .text(let text) = item.content {
                            ArtemisMarkdownView(string: text)
                                .padding(.m + .xs)
                                .background(Color.Artemis.reactionCapsuleColor)
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .frame(maxWidth: 300, alignment: .trailing)
            }
        } else {
            VStack(alignment: .leading, spacing: .s) {
                ForEach(items) { item in
                    content(of: item)
                }
                // A marker only records what Iris did, so it is no answer to copy or rate.
                if message.id != nil, !isCommand {
                    MessageActionBar(message: message, viewModel: viewModel)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func content(of item: IrisMessageItem) -> some View {
        switch item.content {
        case .text(let text):
            ArtemisMarkdownView(string: text)
                .foregroundStyle(.primary)
        case .solutionOffer(let offer):
            IrisSolutionOfferView(offer: offer) { choice in
                viewModel.canChooseSolution(choice, on: message)
            } onChoose: { choice in
                Task { await viewModel.chooseSolution(choice, on: message) }
            }
        case .pointOut(let pointOut):
            IrisPointOutMarkerView(pointOut: pointOut, courseId: courseId)
        case .quiz(let quiz):
            IrisQuizView(quiz: quiz)
        }
    }
}

// MARK: MessageActionBar

private struct MessageActionBar: View {
    let message: IrisMessageResponseDTO
    let viewModel: IrisChatViewModel
    @State private var didCopy = false

    private var plainText: String {
        message.content.compactMap(\.textContent).joined(separator: "\n\n")
    }

    var body: some View {
        HStack(spacing: .l) {
            Button(R.string.localizable.copyText(),
                   systemImage: didCopy ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = plainText
                didCopy = true
                Task {
                    // Reset the checkmark even when the sleep is cancelled early.
                    try? await Task.sleep(for: .seconds(1))
                    didCopy = false
                }
            }
            .labelStyle(.iconOnly)

            ShareLink(item: plainText) {
                Label(R.string.localizable.shareMessage(), systemImage: "square.and.arrow.up")
            }
            .labelStyle(.iconOnly)

            Button(R.string.localizable.rateHelpful(),
                   systemImage: message.helpful == true ? "hand.thumbsup.fill" : "hand.thumbsup") {
                if message.helpful != true, let id = message.id {
                    viewModel.rateMessage(messageId: id, helpful: true)
                }
            }
            .labelStyle(.iconOnly)

            Button(R.string.localizable.rateUnhelpful(),
                   systemImage: message.helpful == false ? "hand.thumbsdown.fill" : "hand.thumbsdown") {
                if message.helpful != false, let id = message.id {
                    viewModel.rateMessage(messageId: id, helpful: false)
                }
            }
            .labelStyle(.iconOnly)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
        .padding(.top, .s)
    }
}

// MARK: Context Chip

struct IrisContextChip: View {
    let title: String
    let onTap: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: .s) {
            Text(title)
                .font(.footnote)
                .lineLimit(1)
                .foregroundStyle(.primary)

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, .m)
        .padding(.vertical, .s)
        .background(Color.Artemis.reactionCapsuleColor, in: Capsule())
    }
}
