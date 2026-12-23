import Foundation
import Navigation
import SharedModels

extension Conversation {
    var shareOrigin: ShareOrigin {
        isPrivate ? .privateConversation : .publicConversation
    }

    /// The origin of a file or an image in a message. The file or the slide of a lecture stays course material wherever
    /// it is linked.
    func shareOrigin(of file: URL) -> ShareOrigin {
        let courseMaterial = ["/files/attachments/", "/files/slides/"]
        let path = file.path(percentEncoded: false)
        return courseMaterial.contains { path.contains($0) } ? .courseMaterial : shareOrigin
    }
}
