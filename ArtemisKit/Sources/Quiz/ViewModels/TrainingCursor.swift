import Foundation
import SharedModels

/// Pages through the training questions of one frozen server-side snapshot.
///
/// The first page tells which questions the session consists of. Every following request repeats that
/// snapshot, and a page that disagrees with it is rejected instead of silently mixing two revisions.
struct TrainingCursor {
    private(set) var request = TrainingPageRequest()
    /// Older servers send no snapshot for unrated practice, so every page is requested as a new session.
    private(set) var legacyUnrated = false
    private var snapshot: [Int64]?
    private var newSession: Bool?
    private var rated: Bool?

    mutating func capture(_ page: TrainingPage) throws {
        guard let first = page.questions.first else { return }
        guard let firstRated = first.isRated, let firstNewSession = first.isNewSession else { throw TrainingError.contract }
        let firstSnapshot = Self.snapshot(of: first, rated: firstRated)
        guard page.questions.allSatisfy({ question in
            question.isRated == firstRated && question.isNewSession == firstNewSession
                && Self.snapshot(of: question, rated: firstRated).map(Set.init) == firstSnapshot.map(Set.init)
        }) else { throw TrainingError.contract }
        if legacyUnrated { return }
        if let snapshot {
            guard rated == firstRated, newSession == firstNewSession, firstSnapshot.map(Set.init) == Set(snapshot) else {
                throw TrainingError.contract
            }
        } else if let firstSnapshot {
            snapshot = firstSnapshot
            newSession = firstNewSession
            rated = firstRated
        } else {
            // Only unrated practice may come without a snapshot.
            guard !firstRated else { throw TrainingError.contract }
            legacyUnrated = true
        }
    }

    /// Prepares the request for the page after the one that was just captured.
    mutating func advance() {
        request.page += 1
        if legacyUnrated {
            request.isNewSession = true
            request.questionIDs = []
        } else {
            request.isNewSession = newSession ?? false
            request.questionIDs = snapshot ?? []
        }
    }

    /// Rated questions always belong to a snapshot, an absent one means an empty snapshot.
    private static func snapshot(of question: DTO.QuizQuestionTraining, rated: Bool) -> [Int64]? {
        rated ? question.questionIds ?? [] : question.questionIds
    }
}
