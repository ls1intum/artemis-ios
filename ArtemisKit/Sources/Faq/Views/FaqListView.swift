//
//  FaqListView.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 24.10.24.
//

import Common
import DesignLibrary
import Navigation
import Notifications
import SharedModels
import SwiftUI

public struct FaqListView: View {
    @Namespace var namespace
    @Environment(NavigationController.self) var navController
    @State private var columnVisibilty: NavigationSplitViewVisibility = .doubleColumn
    @State var viewModel: FaqViewModel
    private let showToolbar: Bool

    private var selectedFaq: Binding<FaqPath?> {
        navController.selectedPathBinding()
    }

    public init(course: CourseForOverviewDTO, showToolbar: Bool = true) {
        self._viewModel = State(initialValue: FaqViewModel(course: course))
        self.showToolbar = showToolbar
    }

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibilty) {
            DataStateView(data: $viewModel.faqs) {
                await viewModel.loadFaq()
            } content: { faqs in
                List(selection: selectedFaq) {
                    if viewModel.searchText.isEmpty {
                        if faqs.isEmpty {
                            ContentUnavailableView(String(localized: .noFaqs), systemImage: "questionmark.circle.dashed")
                                .listRowSeparator(.hidden)
                        } else {
                            ForEach(faqs) { faq in
                                FaqListCell(faq: faq, namespace: namespace)
                            }
                        }
                    } else {
                        if viewModel.searchResults.isEmpty {
                            ContentUnavailableView.search
                                .listRowSeparator(.hidden)
                        } else {
                            ForEach(viewModel.searchResults) { faq in
                                FaqListCell(faq: faq, namespace: namespace)
                            }
                        }
                    }
                }
                .listRowSpacing(.m)
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .searchable(text: $viewModel.searchText)
                .refreshable {
                    await viewModel.loadFaq()
                }
                .contentMargins(.bottom, 80, for: .scrollContent)
                .overlay(alignment: .bottomTrailing) {
                    ProposeFaqButton(viewModel: viewModel)
                        .padding()
                }
            }
            .courseToolbar(overrideWithDismiss: !showToolbar)
        } detail: {
            NavigationStack(path: Bindable(navController).tabPath) {
                Group {
                    if let path = navController.selectedPath as? FaqPath {
                        faqView(path: path)
                            .id(path.id)
                    } else {
                        SelectDetailView()
                    }
                }
                .navigationDestination(for: FaqPath.self) { path in
                    faqView(path: path)
                }
            }
        }
        .task {
            await viewModel.loadFaq()
        }
        .alert(isPresented: $viewModel.showRefreshError, error: viewModel.refreshError, actions: {})
    }

    @ViewBuilder
    func faqView(path: FaqPath) -> some View {
        if showToolbar {
            FaqPathView(path: path)
        } else {
            // Explicity don't use zoom transition in "sheet mode"
            if let faq = path.faq {
                FaqPathView(path: FaqPath(faq: faq, namespace: nil))
            } else {
                FaqPathView(path: FaqPath(id: path.id, courseId: path.courseId ?? 0, namespace: nil))
            }
        }
    }
}

private struct FaqListCell: View {
    let faq: FaqDTO
    let namespace: Namespace.ID
    @Environment(NavigationController.self) var navController

    var body: some View {
        Button {
            navController.selectedPath = FaqPath(faq: faq, namespace: namespace)
        } label: {
            HStack(alignment: .center, spacing: .m) {
                VStack(alignment: .leading, spacing: .m) {
                    if faq.faqState == .proposed {
                        Text(.proposedDescription)
                            .font(.caption)
                    }
                    Text(faq.questionTitle)
                        .font(.title3.bold())
                        .lineLimit(2)
                    if let categories = faq.categories {
                        CategoriesView(categories: categories)
                    }
                    Text(FaqAnswerPreview.text(from: faq.questionAnswer))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)

                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.l)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(faq.accessibilityLabel)
        .listRowBackground(Color.Artemis.exerciseCardBackgroundColor.opacity(0.5))
        .listRowInsets(EdgeInsets())
        .id(FaqPath(faq: faq, namespace: namespace))
        .matchedTransitionSource(id: faq.id, in: namespace)
    }
}

extension FaqDTO {
    /// VoiceOver leaves out the categories by itself, because they can be scrolled inside the row.
    var accessibilityLabel: String {
        var parts = [questionTitle]
        if faqState == .proposed {
            parts.insert(String(localized: .proposedDescription), at: 0)
        }
        parts += categories?.map(\.category) ?? []
        parts.append(FaqAnswerPreview.text(from: questionAnswer))
        return parts.joined(separator: ", ")
    }
}
