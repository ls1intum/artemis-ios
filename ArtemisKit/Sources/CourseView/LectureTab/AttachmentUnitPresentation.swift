import SharedModels

/// What an attachment and video unit shows when it is opened.
enum AttachmentUnitPresentation {
    /// The slides fill the screen.
    case slides(Attachment)
    /// The video fills the screen. `slides` is offered as a button above it when the unit also has an attachment.
    case video(slides: Attachment?)

    /// - Parameter targetsSlide: The caller asks for a given slide, so the slides must open directly.
    init(unit: AttachmentVideoUnit, targetsSlide: Bool) {
        guard let attachment = unit.attachment else {
            self = .video(slides: nil)
            return
        }
        self = unit.videoSource == nil || targetsSlide ? .slides(attachment) : .video(slides: attachment)
    }
}
