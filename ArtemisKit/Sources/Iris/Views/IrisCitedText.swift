import ArtemisMarkdown
import Faq
import Navigation
import SwiftUI

struct IrisCitedText: View {
    @Environment(NavigationController.self) private var navigation
    @State private var presentedFaq: FaqPath?
    let text: String
    let viewModel: IrisChatViewModel

    var body: some View {
        let rendered = IrisCitation.render(text, fallback: fallbackTitle)
        ArtemisMarkdownView(string: rendered.markdown, inlineActions: rendered.citations.compactMapValues(inlineActionGroup))
            .sheet(isPresented: Binding { presentedFaq != nil } set: { if !$0 { presentedFaq = nil } }) {
                if let presentedFaq {
                    NavigationStack {
                        FaqPathView(path: presentedFaq)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button(R.string.localizable.close(), systemImage: "xmark") {
                                        self.presentedFaq = nil
                                    }
                                    .labelStyle(.iconOnly)
                                }
                            }
                    }
                }
            }
    }

    private func inlineActionGroup(_ citations: [IrisCitation]) -> MarkdownInlineAction? {
        guard let first = citations.first else { return nil }
        let additional = citations.dropFirst().map { inlineAction($0) }
        let group: MarkdownInlineAction.Group? = additional.isEmpty ? nil : .init(
            additionalActions: additional,
            badge: R.string.localizable.citationAdditionalCount(additional.count),
            accessibilityLabel: R.string.localizable.citationGroupAccessibilityLabel(title(of: first), additional.count),
            previousTitle: R.string.localizable.citationPrevious(),
            nextTitle: R.string.localizable.citationNext(),
            openTitle: R.string.localizable.citationOpenSource()
        ) { R.string.localizable.citationPosition($0, $1) }
        return inlineAction(first, group: group)
    }

    private func inlineAction(_ citation: IrisCitation, group: MarkdownInlineAction.Group? = nil) -> MarkdownInlineAction {
        // Like the web client, only lecture citations carry metadata. An FAQ id may equal a lecture unit id.
        let metadata = citation.kind == .faq ? nil : Int(citation.entityId).flatMap { viewModel.citations[$0] }
        return MarkdownInlineAction(title: title(of: citation), systemImage: citation.kind.symbol, summary: summary(of: citation, metadata: metadata),
                                    summaryActionTitle: R.string.localizable.citationShowSummary(),
                                    open: openAction(citation, metadata: metadata), group: group)
    }

    /// The web client lists the unit and lecture below a summary, and shows no summary for a citation without one.
    private func summary(of citation: IrisCitation, metadata: IrisCitationMetaDTO?) -> String {
        guard !citation.summary.isEmpty else { return "" }
        let unit = metadata?.lectureUnitTitle.trimmingCharacters(in: .whitespaces) ?? ""
        let lecture = metadata?.lectureTitle.trimmingCharacters(in: .whitespaces) ?? ""
        let details = [unit.isEmpty ? nil : R.string.localizable.citationUnit(unit),
                       lecture.isEmpty ? nil : R.string.localizable.citationLecture(lecture)].compactMap(\.self)
        return details.isEmpty ? citation.summary : citation.summary + "\n\n" + details.joined(separator: "\n")
    }

    private func openAction(_ citation: IrisCitation, metadata: IrisCitationMetaDTO?) -> (@MainActor () -> Void)? {
        if citation.kind == .faq {
            guard let faqId = Int64(citation.entityId) else { return nil }
            return {
                viewModel.cancelCitationNavigation()
                presentedFaq = FaqPath(id: faqId, courseId: viewModel.sessionPath.courseId)
            }
        }
        // Matches the web client: a lecture citation opens only with its metadata and a page or start time.
        guard let metadata, citation.hasPosition else { return nil }
        return {
            let course = navigation.selectedCourse?.id
            let session = navigation.selectedPath as? IrisSessionPath
            Task {
                guard let target = await viewModel.mediaTarget(for: citation),
                      navigation.selectedCourse?.id == course,
                      navigation.courseTab == .iris,
                      (navigation.selectedPath as? IrisSessionPath)?.sessionId == session?.sessionId,
                      navigation.lectureMediaPath.isEmpty else { return }
                navigation.openLectureMedia(courseId: metadata.courseId, lectureId: metadata.lectureId, target: target)
            }
        }
    }

    private func title(of citation: IrisCitation) -> String {
        citation.title.isEmpty ? fallbackTitle(citation.kind) : citation.title
    }

    private func fallbackTitle(_ kind: IrisCitation.Kind) -> String {
        switch kind {
        case .faq: R.string.localizable.citationFaq()
        case .slide, .video, .source: R.string.localizable.citationSource()
        }
    }
}
