import Extensions
import SharedModels
import SwiftUI

/// Shows the video of a unit once it is known whether the server hands out a stream for it.
struct LectureVideoLoader: View {
    let unit: AttachmentVideoUnit
    let identity: String
    @LazyViewModel private var viewModel: LectureVideoLoaderViewModel

    init(unit: AttachmentVideoUnit, page: URL, identity: String) {
        self.unit = unit
        self.identity = identity
        _viewModel = LazyViewModel(wrappedValue: LectureVideoLoaderViewModel(unitId: unit.id, page: page))
    }

    var body: some View {
        Group {
            if let source = viewModel.source {
                LectureVideoContent(unit: unit, videoSource: source, page: viewModel.page, identity: identity,
                                    snapshot: viewModel.snapshot, streamDidFail: viewModel.streamDidFail)
                    .id(source)
            } else {
                ProgressView(String(localized: .videoLoading))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await viewModel.load() }
    }
}
