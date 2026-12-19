import ArtemisMarkdown
import Navigation
import SwiftUI

struct IrisCitedText: View {
    @Environment(NavigationController.self) private var navigation
    let text: String
    let viewModel: IrisChatViewModel

    var body: some View {
        let rendered = IrisCitation.render(text, fallback: fallbackTitle)
        ArtemisMarkdownView(string: rendered.markdown, inlineActions: rendered.citations.compactMapValues(inlineActionGroup))
    }

    private func inlineActionGroup(_ citations: [IrisCitation]) -> MarkdownInlineAction? {
        guard let first = citations.first else { return nil }
        let additional = citations.dropFirst().map { inlineAction($0) }
        let group: MarkdownInlineAction.Group? = additional.isEmpty ? nil : .init(
            additionalActions: additional,
            badge: R.string.localizable.citationAdditionalCount(additional.count),
            previousTitle: R.string.localizable.citationPrevious(),
            nextTitle: R.string.localizable.citationNext(),
            openTitle: R.string.localizable.citationOpenSource()
        )
        return inlineAction(first, group: group)
    }

    private func inlineAction(_ citation: IrisCitation, group: MarkdownInlineAction.Group? = nil) -> MarkdownInlineAction {
        let metadata = viewModel.citations[citation.entityId]
        let title = citation.title.isEmpty ? fallbackTitle(citation.kind) : citation.title
        return MarkdownInlineAction(title: title, systemImage: citation.kind.symbol, summary: citation.summary,
                                    summaryActionTitle: R.string.localizable.citationShowSummary(),
                                    open: openAction(citation, metadata: metadata), group: group)
    }

    private func openAction(_ citation: IrisCitation, metadata: IrisCitationMetaDTO?) -> (@MainActor () -> Void)? {
        if citation.kind == .faq {
            return {
                viewModel.cancelCitationNavigation()
                navigation.goToFaq(courseId: viewModel.sessionPath.courseId, faqId: Int64(citation.entityId))
            }
        }
        guard let metadata else { return nil }
        return {
            let course = navigation.selectedCourse?.id
            let session = navigation.selectedPath as? IrisSessionPath
            Task {
                guard let target = await viewModel.mediaTarget(for: citation),
                      navigation.selectedCourse?.id == course,
                      (navigation.selectedPath as? IrisSessionPath)?.sessionId == session?.sessionId,
                      navigation.lectureMediaPath.isEmpty else { return }
                navigation.openLectureMedia(courseId: metadata.courseId, lectureId: metadata.lectureId, target: target)
            }
        }
    }

    private func fallbackTitle(_ kind: IrisCitation.Kind) -> String {
        switch kind {
        case .faq: R.string.localizable.citationFaq()
        case .slide, .video, .source: R.string.localizable.citationSource()
        }
    }
}
