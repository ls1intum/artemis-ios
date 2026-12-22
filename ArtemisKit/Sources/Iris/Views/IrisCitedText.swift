import ArtemisMarkdown
import Navigation
import SwiftUI

struct IrisCitedText: View {
    @Environment(NavigationController.self) private var navigation
    @Environment(\.openURL) private var openURL
    let text: String
    let viewModel: IrisChatViewModel

    var body: some View {
        let rendered = IrisCitation.render(text, fallback: fallbackTitle)
        ArtemisMarkdownView(string: rendered.markdown, inlineActions: rendered.citations.compactMapValues(inlineActionGroup))
            // A block that cannot show bubbles, such as one with a remote image, keeps its citations as links that open like them.
            .environment(\.openURL, OpenURLAction { url in
                guard let first = rendered.citations[url]?.first else {
                    openURL(url)
                    return .handled
                }
                openAction(first, metadata: first.lectureMetadata(in: viewModel.citations))?()
                return .handled
            })
    }

    private func inlineActionGroup(_ citations: [IrisCitation]) -> MarkdownInlineAction? {
        guard let first = citations.first else { return nil }
        let additional = citations.dropFirst().map { inlineAction($0) }
        let group: MarkdownInlineAction.Group? = additional.isEmpty ? nil : .init(
            additionalActions: additional,
            badge: String(localized: .citationAdditionalCount(additional.count)),
            accessibilityLabel: String(localized: .citationGroupAccessibilityLabel(title(of: first), additional.count)),
            previousTitle: String(localized: .citationPrevious),
            nextTitle: String(localized: .citationNext),
            openTitle: String(localized: .citationOpenSource)
        ) { String(localized: .citationPosition($0, $1)) }
        return inlineAction(first, group: group)
    }

    private func inlineAction(_ citation: IrisCitation, group: MarkdownInlineAction.Group? = nil) -> MarkdownInlineAction {
        let metadata = citation.lectureMetadata(in: viewModel.citations)
        return MarkdownInlineAction(title: title(of: citation), systemImage: citation.kind.symbol, summary: summary(of: citation, metadata: metadata),
                                    summaryActionTitle: String(localized: .citationShowSummary),
                                    open: openAction(citation, metadata: metadata), group: group)
    }

    /// The web client lists the unit and lecture below a summary, and shows no summary for a citation without one.
    private func summary(of citation: IrisCitation, metadata: IrisCitationMetaDTO?) -> String {
        guard !citation.summary.isEmpty else { return "" }
        let unit = metadata?.lectureUnitTitle.trimmingCharacters(in: .whitespaces) ?? ""
        let lecture = metadata?.lectureTitle.trimmingCharacters(in: .whitespaces) ?? ""
        let details = [unit.isEmpty ? nil : String(localized: .citationUnit(unit)),
                       lecture.isEmpty ? nil : String(localized: .citationLecture(lecture))].compactMap(\.self)
        return details.isEmpty ? citation.summary : citation.summary + "\n\n" + details.joined(separator: "\n")
    }

    private func openAction(_ citation: IrisCitation, metadata: IrisCitationMetaDTO?) -> (@MainActor () -> Void)? {
        // Matches the web client: a citation opens only with lecture metadata and a page or start time.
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
        case .faq: String(localized: .citationFaq)
        case .slide, .video, .source: String(localized: .citationSource)
        }
    }
}
