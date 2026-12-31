//
//  LiveQuizChip.swift
//  ArtemisKit
//

import DesignLibrary
import SharedModels
import SwiftUI

/// Marks a quiz that is running, until it ends.
struct LiveQuizChip: View {
    let end: Date

    var body: some View {
        // The end is an entry of its own, so the chip also disappears while the list stays open.
        TimelineView(.explicit([.now, end])) { context in
            if context.date < end {
                Chip(text: String(localized: .liveQuiz), backgroundColor: Color.Artemis.badgeSuccessColor, padding: .s)
            }
        }
    }
}

extension Exercise {
    /// When the running quiz ends, or nil if the exercise is not a running quiz.
    func liveQuizEnd(at date: Date = .now) -> Date? {
        guard case .quiz(let quiz) = self,
              quiz.quizEnded != true,
              quiz.releaseDate ?? .distantPast <= date else {
            return nil
        }
        // Each batch runs for the duration of the quiz, but not longer than the due date of the exercise.
        let batchEnds = (quiz.quizBatches ?? []).filter { $0.started == true && $0.ended != true }.map { batch in
            guard let startTime = batch.startTime, let duration = quiz.duration else {
                return Date.distantFuture
            }
            return startTime.addingTimeInterval(TimeInterval(duration))
        }
        guard let lastEnd = batchEnds.max() else {
            return nil
        }
        let end = min(lastEnd, quiz.dueDate ?? .distantFuture)
        return date < end ? end : nil
    }
}
