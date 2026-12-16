import DesignLibrary
import Navigation
import RswiftResources
import SwiftUI

/// The marker of a slide or video position that Iris pointed at. It opens the lecture
/// unit when the lecture is known, and is a plain label otherwise.
struct IrisPointOutMarkerView: View {
    let pointOut: IrisPointOut
    let courseId: Int

    @Environment(NavigationController.self) private var navigationController

    var body: some View {
        if let lectureId = pointOut.lectureId {
            Button(label, systemImage: "location.fill") {
                navigationController.goToLecture(courseId: courseId, lectureId: lectureId, target: pointOut.mediaTarget)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .frame(minHeight: .buttonMinSize)
        } else {
            Label(label, systemImage: "location.fill")
                .font(.footnote)
                .padding(.horizontal, .m)
                .padding(.vertical, .s)
                .background(Color.Artemis.reactionCapsuleColor, in: Capsule())
        }
    }

    private var label: String {
        let unit = pointOut.lectureUnitName
        switch (pointOut.labelledPosition, unit) {
        case let (.page(page), unit?):
            return R.string.localizable.pointOutPageInUnit(page, unit)
        case let (.page(page), nil):
            return R.string.localizable.pointOutPage(page)
        case let (.timestamp(seconds), unit?):
            return R.string.localizable.pointOutTimestampInUnit(seconds.formattedPosition, unit)
        case let (.timestamp(seconds), nil):
            return R.string.localizable.pointOutTimestamp(seconds.formattedPosition)
        case let (.pageAndTimestamp(page, seconds), unit?):
            return R.string.localizable.pointOutPageAndTimestampInUnit(page, seconds.formattedPosition, unit)
        case let (.pageAndTimestamp(page, seconds), nil):
            return R.string.localizable.pointOutPageAndTimestamp(page, seconds.formattedPosition)
        }
    }
}

private extension Double {
    /// `mm:ss`, or `h:mm:ss` for a video of an hour or longer.
    var formattedPosition: String {
        let duration = Duration.seconds(max(0, self).rounded(.down))
        return self >= 3600
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2)))
    }
}
