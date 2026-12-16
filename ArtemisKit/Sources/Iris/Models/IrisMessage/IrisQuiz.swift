import Foundation

/// Wire format of an `mcq` (one question) or `mcq-set` (`questions`) `attributes`
/// block of an answer of Iris, mirroring the web client's `McqData` and `McqSetData`.
/// Only what a read-only rendering needs is decoded: the correctness of the options,
/// the explanation and the student's response are left out.
struct IrisQuiz: Decodable, Hashable {
    static let singleType = "mcq"
    static let setType = "mcq-set"

    /// The valid questions in order. Never empty.
    let questions: [IrisQuizQuestion]

    private enum CodingKeys: String, CodingKey {
        case type, questions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if try container.decode(String.self, forKey: .type) == Self.setType {
            // A question that does not hold up must not take the others of the set with it.
            questions = try container.decode([LossyQuestion].self, forKey: .questions).compactMap(\.question)
        } else {
            questions = [try IrisQuizQuestion(from: decoder)]
        }
        guard !questions.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "A quiz needs a valid question."))
        }
    }

    private struct LossyQuestion: Decodable {
        let question: IrisQuizQuestion?

        init(from decoder: Decoder) throws {
            // Decoding never throws: an invalid question is dropped by the caller.
            question = try? IrisQuizQuestion(from: decoder)
        }
    }
}

/// A multiple-choice question. Like the web client, it needs a question text and at
/// least two options with text.
struct IrisQuizQuestion: Decodable, Hashable {
    let question: String
    let options: [String]

    private enum CodingKeys: String, CodingKey {
        case question, options
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        question = try container.decode(String.self, forKey: .question)
        options = try container.decode([Option].self, forKey: .options).map(\.text)
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              options.count >= 2,
              !options.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "A question needs a text and two options with text."))
        }
    }

    private struct Option: Decodable {
        let text: String
    }
}

extension IrisQuizQuestion {
    /// An option with the letter that names it.
    struct LabelledOption: Hashable, Identifiable {
        /// The position of the option in the question.
        let id: Int
        let text: String

        var label: String {
            String(UnicodeScalar(UInt8(ascii: "A") + UInt8(id % 26)))
        }
    }

    /// The options in order, lettered A, B, C and so on like in the web client.
    var labelledOptions: [LabelledOption] {
        options.enumerated().map { LabelledOption(id: $0.offset, text: $0.element) }
    }
}
