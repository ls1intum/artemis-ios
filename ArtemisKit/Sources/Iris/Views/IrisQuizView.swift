import DesignLibrary
import RswiftResources
import SwiftUI

/// A quiz of an answer of Iris, read-only: the questions with their options, but neither
/// a way to answer nor the solution. Answering is only possible in the web client.
struct IrisQuizView: View {
    let quiz: IrisQuiz

    var body: some View {
        VStack(alignment: .leading, spacing: .m) {
            ForEach(Array(quiz.questions.enumerated()), id: \.offset) { _, question in
                GroupBox {
                    VStack(alignment: .leading, spacing: .s) {
                        Text(question.question)
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(question.labelledOptions) { option in
                            HStack(alignment: .firstTextBaseline, spacing: .s) {
                                Text(option.label)
                                    .bold()
                                Text(option.text)
                            }
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            Label(R.string.localizable.quizAnswerInBrowser(), systemImage: "safari")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
