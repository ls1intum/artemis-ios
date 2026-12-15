import Navigation
import SwiftUI
import SharedModels
import DesignLibrary
import Extensions
import Common
import UserStore

private struct LectureAttachmentPreview {
    let file: LectureAttachmentFile
    let page: Int?
    let identity: String
}

private struct LectureAttachmentSelection {
    let attachment: Attachment?
    let studentVersion: String?
    let originalSlideNumber: Int?
    let visibleSlideNumbers: [Int]?
}

struct LectureAttachmentSheet: View {
    let attachment: Attachment?
    var lectureId: Int?
    var lectureName: String?
    var identity: String = "attachment"
    var explicitPage: Int?
    var originalSlideNumber: Int?
    var visibleSlideNumbers: [Int]?
    var studentVersion: String?
    var prefersStudentCopy = false
    var refreshSlide: (() async -> DataState<LectureSlideAccess>)?
    var loadFile: (String, String?) async -> DataState<LectureAttachmentFile> = { link, name in
        await LectureServiceFactory.shared.getAttachmentFile(link: link, name: name)
    }

    @State private var snapshot = LectureMediaSession.capture()
    @State private var previewState: DataState<LectureAttachmentPreview> = .loading
    @State private var generation = LectureMediaLoadGeneration()

    var body: some View {
        DataStateView(data: $previewState, retryHandler: { await loadAttachment() }) { preview in
            let file = preview.file
            let url = file.url
            if url.pathExtension.lowercased() == "pdf" {
                LecturePDFReader(url: url, explicitPage: preview.page,
                                 progress: snapshot?.progress(identity: preview.identity + (file.studentVersion ? "/student" : "/original")),
                                 requiresExactPage: originalSlideNumber != nil || refreshSlide != nil)
            } else {
                QuickLookController(url: url)
            }
        }
        .task { await loadAttachment() }
        .onDisappear {
            generation.cancel()
            removeTemporaryFile(previewState.value?.file)
        }
        .onUserSessionChange {
            if snapshot?.isCurrent != true {
                generation.cancel()
                removeTemporaryFile(previewState.value?.file)
                previewState = .failure(error: UserFacingError(title: LectureMediaError.sessionChanged.localizedDescription))
            }
        }
    }

    private func loadAttachment() async {
        let request = generation.begin()
        guard let snapshot, snapshot.isCurrent else {
            previewState = .failure(error: UserFacingError(title: LectureMediaError.sessionChanged.localizedDescription))
            return
        }
        removeTemporaryFile(previewState.value?.file)
        previewState = .loading
        guard let selection = await selection(for: request, snapshot: snapshot) else { return }
        let loadedIdentity = identity + (selection.attachment.map { "/attachment/\($0.id)" } ?? "")
        var result: DataState<LectureAttachmentFile>
        if let lectureId, let lectureName {
            result = await loadFile("/api/core/files/attachments/lectures/\(lectureId)/merge-pdf", lectureName)
        } else if let link = selection.studentVersion ?? selection.attachment?.link, !link.isEmpty {
            let normalized = LectureMediaSource.attachmentLink(link)
            let studentLink = prefersStudentCopy && selection.studentVersion == nil
                ? URL(string: normalized).flatMap(LectureMediaSource.studentAttachmentURL(from:))?.relativeString : nil
            result = await loadFile(studentLink ?? normalized, selection.attachment?.name)
        } else {
            result = .failure(error: UserFacingError(title: R.string.localizable.lectureAttachmentNoDownloadLink()))
        }
        if selection.studentVersion != nil, case .done(let file) = result {
            result = .done(response: LectureAttachmentFile(url: file.url, studentVersion: true))
        }
        guard !Task.isCancelled, generation.accepts(request) else {
            removeTemporaryFile(result.value)
            return
        }
        guard snapshot.isCurrent else {
            removeTemporaryFile(result.value)
            previewState = .failure(error: UserFacingError(title: LectureMediaError.sessionChanged.localizedDescription))
            return
        }
        var resolvedPage = explicitPage
        if let original = selection.originalSlideNumber, case .done(let file) = result {
            guard let page = LectureMediaSlidePage.page(original: original, visibleNumbers: selection.visibleSlideNumbers ?? [], studentVersion: file.studentVersion) else {
                removeTemporaryFile(result.value)
                previewState = .failure(error: UserFacingError(title: R.string.localizable.lectureSlideUnavailable()))
                return
            }
            resolvedPage = page
        }
        switch result {
        case .done(let file):
            // Publish the document and its target as one value. A separate State
            // read inside DataStateView's closure can retain its initial page.
            previewState = .done(response: LectureAttachmentPreview(file: file, page: resolvedPage, identity: loadedIdentity))
        case .failure(let error): previewState = .failure(error: error)
        case .loading:
            previewState = .failure(error: UserFacingError(title: R.string.localizable.lectureAttachmentLoadFailed()))
        }
    }
    private func selection(for request: UUID, snapshot: LectureMediaSession) async -> LectureAttachmentSelection? {
        guard let refreshSlide else {
            return LectureAttachmentSelection(attachment: attachment, studentVersion: studentVersion,
                                              originalSlideNumber: originalSlideNumber, visibleSlideNumbers: visibleSlideNumbers)
        }
        let refreshed = await refreshSlide()
        guard !Task.isCancelled, generation.accepts(request) else { return nil }
        guard snapshot.isCurrent else {
            previewState = .failure(error: UserFacingError(title: LectureMediaError.sessionChanged.localizedDescription))
            return nil
        }
        switch refreshed {
        case .done(let access):
            // File details and visibility were validated against one unchanged revision.
            return LectureAttachmentSelection(attachment: access.attachment, studentVersion: access.studentVersion,
                                              originalSlideNumber: access.originalSlideNumber, visibleSlideNumbers: access.visibleSlideNumbers)
        case .failure(let error): previewState = .failure(error: error)
        case .loading:
            previewState = .failure(error: UserFacingError(title: R.string.localizable.lectureSlideInfoLoadFailed()))
        }
        return nil
    }

    private func removeTemporaryFile(_ file: LectureAttachmentFile?) {
        guard let file else { return }
        let directory = file.url.deletingLastPathComponent()
        guard directory.lastPathComponent.hasPrefix("lecture-media-") else { return }
        try? FileManager.default.removeItem(at: directory)
    }
}

struct AttachmentUnitContent: View {
    let attachmentUnit: AttachmentVideoUnit?
    var lectureId: Int?
    var lectureName: String?
    var identity: String = "attachment"
    var explicitPage: Int?
    var originalSlideNumber: Int?
    var visibleSlideNumbers: [Int]?
    var studentVersion: String?
    var refreshSlide: (() async -> DataState<LectureSlideAccess>)?
    var preferredMedia: LectureMediaTarget.Media?

    var body: some View {
        if let lectureId, let lectureName {
            LectureAttachmentSheet(
                attachment: nil,
                lectureId: lectureId,
                lectureName: lectureName,
                identity: identity,
                explicitPage: explicitPage,
                originalSlideNumber: originalSlideNumber,
                visibleSlideNumbers: visibleSlideNumbers,
                studentVersion: studentVersion,
                refreshSlide: refreshSlide
            )
        } else if let unit = attachmentUnit {
            if let attachment = unit.attachment, preferredMedia == .slides || unit.videoSource == nil || explicitPage != nil || originalSlideNumber != nil || refreshSlide != nil {
                LectureAttachmentSheet(
                    attachment: attachment,
                    identity: identity,
                    explicitPage: explicitPage,
                    originalSlideNumber: originalSlideNumber,
                    visibleSlideNumbers: visibleSlideNumbers,
                    studentVersion: studentVersion,
                    prefersStudentCopy: preferredMedia == .slides,
                    refreshSlide: refreshSlide
                )
            } else {
                Group {
                    if let source = unit.videoSource, let url = URL(string: source), LectureMediaSource.classify(url) != .invalid {
                        LectureVideoContent(unit: unit, videoSource: url, identity: identity)
                    } else {
                        ContentUnavailableView(R.string.localizable.lectureMediaUnavailable(), systemImage: "video.slash",
                                               description: Text(R.string.localizable.lectureMediaUnavailableDescription()))
                    }
                }
                .toolbar {
                    if let attachment = unit.attachment {
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink {
                                LectureAttachmentSheet(
                                    attachment: attachment,
                                    identity: identity,
                                    explicitPage: explicitPage,
                                    originalSlideNumber: originalSlideNumber,
                                    visibleSlideNumbers: visibleSlideNumbers,
                                    studentVersion: studentVersion,
                                    refreshSlide: refreshSlide
                                )
                                    .navigationTitle(attachment.name ?? "Slides")
                            } label: {
                                Label(R.string.localizable.lectureSlides(), systemImage: "doc.richtext")
                            }
                        }
                    }
                }
            }
        } else {
            ContentUnavailableView(R.string.localizable.lectureAttachmentUnavailable(), systemImage: "doc.questionmark")
        }
    }
}
