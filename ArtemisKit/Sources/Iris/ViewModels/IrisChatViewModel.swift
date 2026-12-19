//
//  IrisChatViewModel.swift
//  ArtemisKit
//
//  Created by Senan Aslan on 25.05.26.
//

import Common
import Foundation
import Navigation
import SharedModels
import SwiftUI

@MainActor
@Observable
final class IrisChatViewModel {
    let sessionPath: IrisSessionPath
    private let httpService: IrisChatHttpService

    @ObservationIgnored private var historyRequest: UUID?
    @ObservationIgnored private var citationRequest: UUID?

    private(set) var citations: [Int: IrisCitationMetaDTO] = [:]
    var messages: DataState<[IrisMessageResponseDTO]> = .loading
    var stages: [IrisStageDTO] = []
    var sessionTitle: String?
    var suggestions: [String] = []
    var rateLimitInfo: IrisRateLimitInformation?
    var inputText = ""

    /// The context the server currently associates with this session. Seeded
    /// from the session DTO and advanced to `pendingContext` after each
    /// successful send that carried one.
    private(set) var committedContext: SessionContext?

    /// A not-yet-sent context override chosen via the "+" sheet. `nil` means the
    /// next message keeps the committed context.
    private(set) var pendingContext: SessionContext?

    /// Pending wins over committed for display and for the next send.
    var effectiveSelection: SessionContext? {
        pendingContext ?? committedContext
    }

    /// The selection to render as a chip — only lecture/exercise contexts get
    /// one; the implicit base course chat never shows a chip.
    var displayedChipContext: SessionContext? {
        guard let selection = effectiveSelection else { return nil }
        switch selection.mode {
        case .lecture, .textExercise, .programmingExercise:
            return selection
        default:
            return nil
        }
    }

    /// True while the last known message is the user's — i.e. we sent it but the
    /// reply (which only arrives over the websocket `MESSAGE` payload)
    /// hasn't landed yet — or while Iris answers a clicked solution choice.
    /// A marker of Iris pointing at a slide arrives before the answer and does not end the wait.
    /// Drives the inline loading indicator.
    var isAwaitingResponse: Bool {
        messages.value?.last { $0.sender != .command }?.sender == .user || isAwaitingChoiceAnswer
    }

    /// Progress of a solution choice made in this chat.
    private enum SolutionChoiceState {
        case idle
        /// The request is in flight.
        case sending(messageId: Int, startsAnswer: Bool)
        /// The server accepted the choice; the answer of Iris is on its way.
        case awaitingAnswer(messageId: Int)
    }

    private var choiceState: SolutionChoiceState = .idle

    /// Like the web client, only a choice made in this chat waits for Iris. An
    /// unanswered click from an earlier visit shows no loading indicator, so a
    /// run that never reports back cannot leave one spinning for good.
    private var isAwaitingChoiceAnswer: Bool {
        switch choiceState {
        case .idle:
            false
        case .sending(_, let startsAnswer):
            startsAnswer
        case .awaitingAnswer(let messageId):
            // Ends with the answer of Iris, or when a failed run reopens the offer.
            messages.value?.first { $0.id == messageId }?.solutionOffer?.response.map { $0.answerMessageId == nil } ?? false
        }
    }

    /// Counts the updates of each message and reloads of the whole list, so a
    /// late HTTP response can tell whether a newer state arrived meanwhile.
    /// Comparing values cannot: an offer reopened after a failed run equals its
    /// state before the click.
    @ObservationIgnored private var messageRevisions: [Int: Int] = [:]
    @ObservationIgnored private var listRevision = 0

    /// The message with the newest solution offer of Iris' current turn, that is
    /// since the student's last own message or the last context switch. Only it
    /// can still be answered; a later proactive message of Iris keeps it open.
    /// Mirrors the server's `IrisSolutionOfferDTO.latestIn`.
    private var latestOfferMessage: IrisMessageResponseDTO? {
        messages.value?
            .reversed()
            .prefix { $0.sender != .user && $0.sender != .ctxswap }
            .first { $0.solutionOffer != nil }
    }

    /// A choice belongs to the context of its offer, so it waits while another
    /// context is chosen but not sent yet. Compared by mode and entity only:
    /// the pending context carries a display name, and the committed one is
    /// unknown until the session list has loaded.
    private func hasUnsentContext(for offer: IrisSolutionOffer) -> Bool {
        guard let pending = pendingContext, let mode = offer.chatMode, let entityId = offer.entityId else { return false }
        return pending.mode != mode || pending.entityId != entityId
    }

    /// First non-internal stage that isn't `done`/`skipped`. Covers `inProgress`,
    /// `notStarted` and `error` in one pass (mirrors the Angular client's
    /// `firstUnfinished`). Nil once the pipeline is fully done — the loading
    /// row then falls back to a generic label while the `MESSAGE` frame lands.
    var currentStage: IrisStageDTO? {
        stages.first { !$0.internal && $0.state != .done && $0.state != .skipped }
    }

    var error: UserFacingError?
    var showError: Binding<Bool> {
        Binding(get: {
            self.error != nil
        }, set: { newValue in
            if !newValue {
                self.error = nil
            }
        })
    }

    init(sessionPath: IrisSessionPath,
         session: IrisSessionDTO?,
         httpService: IrisChatHttpService = IrisChatHttpServiceFactory.shared) {
        self.sessionPath = sessionPath
        self.inputText = sessionPath.defaultInput
        self.httpService = httpService
        self.sessionTitle = session?.title
        self.committedContext = session?.context
        self.pendingContext = sessionPath.contextSource.map(SessionContext.init(source:))
    }

    /// Also catches up after returning from the background, because the websocket does not replay missed replies.
    /// A failure is shown only while no conversation is visible, so a flaky network on resume never wipes the chat.
    func loadMessages() async {
        let request = UUID()
        let revisions = messageRevisions
        historyRequest = request
        let result = await httpService.getChatSession(courseId: sessionPath.courseId, sessionId: sessionPath.sessionId)
        guard historyRequest == request, !Task.isCancelled else { return }
        if case .done(let session) = result, session.id == sessionPath.sessionId {
            mergeCitations(session.citationInfo, preferExisting: messageRevisions != revisions)
            applyHistory(session.messages ?? [], since: revisions)
            return
        }

        // Older servers still provide the standalone messages endpoint.
        let fallback = await httpService.getMessages(sessionId: sessionPath.sessionId)
        guard historyRequest == request, !Task.isCancelled else { return }
        if case .done(let response) = fallback {
            applyHistory(response, since: revisions)
        } else if messageRevisions == revisions, messages.value == nil {
            messages = fallback
        }
    }

    private func applyHistory(_ response: [IrisMessageResponseDTO], since revisions: [Int: Int]) {
        // The server is authoritative, except for a message that changed while the request ran, like a rating or a live reply.
        // Kept as they are: re-upserting would count as a newer state of each message.
        let newer = (messages.value ?? []).filter { $0.id.map { messageRevisions[$0] != revisions[$0] } ?? false }
        let newerById = Dictionary(newer.compactMap { message in message.id.map { ($0, message) } }) { _, last in last }
        let returnedIds = Set(response.compactMap(\.id))
        listRevision += 1
        messages = .done(response: response.map { $0.id.flatMap { newerById[$0] } ?? $0 }
                         + newer.filter { $0.id.map { !returnedIds.contains($0) } ?? false })
    }

    private func mergeCitations(_ incoming: [IrisCitationMetaDTO]?, preferExisting: Bool = false) {
        for citation in incoming ?? [] where !preferExisting || citations[citation.entityId] == nil {
            citations[citation.entityId] = citation
        }
    }

    func mediaTarget(for citation: IrisCitation) async -> LectureMediaTarget? {
        let request = UUID()
        citationRequest = request
        guard citation.kind == .slide, citation.page != nil, let unitId = Int(citation.entityId),
              let version = citation.attachmentVersion, version > 0 else {
            return citation.target(verifiedAttachmentVersion: nil)
        }
        let result = await httpService.getMaterialVersion(unitId: unitId)
        guard citationRequest == request, !Task.isCancelled else { return nil }
        return citation.target(verifiedAttachmentVersion: result.value?.attachmentVersion.map(Int.init))
    }

    /// Subscribes to the session's websocket and forwards frames until the
    /// enclosing `.task` is cancelled (the view is actually removed). Driven from
    /// `.task` rather than `onAppear`/`onDisappear`, whose spurious callbacks
    /// during a `NavigationSplitView`/`TabView` transition previously tore down the
    /// live subscription and left the chat stuck awaiting a reply.
    func observeWebsocket() async {
        let sessionId = sessionPath.sessionId
        let stream = await IrisWebsocketServiceFactory.shared.subscribe(sessionId: sessionId)
        for await dto in stream {
            handleWebsocketDTO(dto)
        }
    }

    /// Sets the pending context from the sheet's "Set" action.
    func commitPendingSelection(_ context: SessionContext) {
        pendingContext = context
    }

    /// Removes the chip: drops the override and reverts to the base course chat
    /// for the next message.
    func clearPendingSelection() {
        pendingContext = SessionContext(mode: .course, entityId: sessionPath.courseId)
    }

    func sendMessage() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let content = [IrisMessageContentDTO.text(text)]

        // Only attach the pending context when it actually differs from what the
        // server already has, so we don't resend the same context every message.
        var pendingContextDTO: IrisPendingContextDTO?
        if let pending = pendingContext, pending != committedContext {
            pendingContextDTO = IrisPendingContextDTO(
                mode: pending.mode,
                entityId: pending.entityId)
        }
        let request = IrisMessageRequestDTO(content: content, pendingContext: pendingContextDTO)

        Task { [weak self] in
            guard let self else { return }
            let result = await httpService.sendMessage(sessionId: sessionPath.sessionId, request: request)
            switch result {
            case .done(let response):
                inputText = ""
                // The send succeeded with `pendingContext`; it is now the
                // session's context, so promote it and clear the override.
                if let pending = pendingContext {
                    committedContext = pending
                    pendingContext = nil
                }
                upsert(message: response)
            case .failure(let error):
                self.error = error
            case .loading:
                break
            }
        }
    }

    func rateMessage(messageId: Int, helpful: Bool) {
        Task { [weak self] in
            guard let self else { return }
            let result = await httpService.rateMessage(
                sessionId: sessionPath.sessionId, messageId: messageId, helpful: helpful)
            switch result {
            case .done(let response):
                upsert(message: response)
            case .failure(let error):
                self.error = error
            case .loading:
                break
            }
        }
    }

    /// Whether `choice` can be tapped on the solution offer in `message` now.
    /// Reads the current state of the offer rather than the row's copy, so a
    /// tap on an offer the websocket has just answered does nothing.
    func canChooseSolution(_ choice: IrisSolutionChoice, on message: IrisMessageResponseDTO) -> Bool {
        if case .sending = choiceState { return false }
        guard let latest = latestOfferMessage, latest.id != nil, latest.id == message.id,
              let offer = latest.solutionOffer, offer.response == nil,
              offer.knownChoices.contains(choice) else { return false }
        // Declining the summary starts no answer of Iris, so it stays available at the rate limit.
        return !hasUnsentContext(for: offer) && (!choice.startsAnswer || rateLimitInfo?.isExceeded != true)
    }

    /// Answers the solution offer in `message` with a button. The answer of Iris
    /// arrives over the websocket like any other reply.
    func chooseSolution(_ choice: IrisSolutionChoice, on message: IrisMessageResponseDTO) async {
        guard let id = message.id, canChooseSolution(choice, on: message) else { return }
        let revisionBeforeChoice = revision(of: id)
        choiceState = .sending(messageId: id, startsAnswer: choice.startsAnswer)

        let result = await httpService.chooseSolution(sessionId: sessionPath.sessionId, messageId: id, choice: choice)
        switch result {
        case .done(let response):
            choiceState = choice.startsAnswer ? .awaitingAnswer(messageId: id) : .idle
            // Keep a newer state of the offer, such as the id of its answer or
            // its reopening after a failed run.
            if revision(of: id) == revisionBeforeChoice {
                upsert(message: response)
            }
        case .failure(let error):
            choiceState = .idle
            self.error = error
        case .loading:
            choiceState = .idle
        }
    }

    private func revision(of messageId: Int) -> [Int] {
        [listRevision, messageRevisions[messageId, default: 0]]
    }

    func deleteSession() async -> Bool {
        let result = await httpService.deleteSession(sessionId: sessionPath.sessionId)
        switch result {
        case .success:
            return true
        case .failure(let networkError):
            self.error = UserFacingError(title: networkError.localizedDescription)
            return false
        case .loading, .notStarted:
            return false
        }
    }

    private func handleWebsocketDTO(_ dto: IrisChatWebsocketDTO) {
        updateMeta(from: dto)

        switch dto.type {
        case .message:
            guard let message = dto.message else { return }
            upsert(message: message)
        case .status, .unknown:
            break
        }
    }

    /// Replaces an existing message with the same id, or appends if unknown.
    /// A message can arrive both via the HTTP send response and the websocket,
    /// so plain append would duplicate.
    private func upsert(message: IrisMessageResponseDTO) {
        if let id = message.id {
            messageRevisions[id, default: 0] += 1
        }
        var current = messages.value ?? []
        if let id = message.id, let index = current.firstIndex(where: { $0.id == id }) {
            current[index] = message
        } else {
            current.append(message)
        }
        messages = .done(response: current)
    }

    /// Merges only the fields the server actually sent. `STATUS` payloads omit
    /// most fields (see `IrisChatWebsocketDTO`); writing nil would wipe state.
    private func updateMeta(from dto: IrisChatWebsocketDTO) {
        mergeCitations(dto.citationInfo)
        if let stages = dto.stages {
            self.stages = stages
        }
        if let title = dto.sessionTitle {
            sessionTitle = title
        }
        if let suggestions = dto.suggestions {
            self.suggestions = suggestions
        }
        if let rateLimit = dto.rateLimitInfo {
            rateLimitInfo = rateLimit
        }
    }
}
