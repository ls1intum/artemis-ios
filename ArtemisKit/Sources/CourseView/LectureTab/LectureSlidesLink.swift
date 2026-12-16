import DesignLibrary
import RswiftResources
import SharedModels
import SwiftUI

/// The button above a lecture video that opens the slides of the same unit.
struct LectureSlidesLink: View {
    let attachment: Attachment
    let identity: String
    var visibleSlideNumbers: [Int]?
    var studentVersion: String?

    var body: some View {
        HStack {
            NavigationLink {
                LectureAttachmentSheet(attachment: attachment, identity: identity, visibleSlideNumbers: visibleSlideNumbers,
                                       studentVersion: studentVersion)
                    .navigationTitle(attachment.name ?? R.string.localizable.lectureSlides())
            } label: {
                Label(R.string.localizable.lectureSlides(), systemImage: "doc.richtext")
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, .m)
        .padding(.vertical, .s)
    }
}
