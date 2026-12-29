import DesignLibrary
import SharedModels
import SwiftUI

/// The symbol of the exercise type, which VoiceOver reads as the name of the type.
struct ExerciseTypeIcon: View {
    let exercise: Exercise

    var body: some View {
        exercise.image
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(Color.Artemis.primaryLabel)
            .frame(width: .smallImage)
            .accessibilityLabel(exercise.typeName.map { Text($0) } ?? Text(verbatim: ""))
            .accessibilityHidden(exercise.typeName == nil)
    }
}

extension Exercise {
    /// The name of the type, or nil for a type that this version of the app does not know.
    var typeName: LocalizedStringResource? {
        switch self {
        case .fileUpload: .exerciseTypeFileUpload
        case .modeling: .exerciseTypeModeling
        case .programming: .exerciseTypeProgramming
        case .quiz: .exerciseTypeQuiz
        case .text: .exerciseTypeText
        case .unknown: nil
        }
    }
}
