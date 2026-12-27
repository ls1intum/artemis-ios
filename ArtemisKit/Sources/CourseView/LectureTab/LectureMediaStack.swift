import Navigation
import SwiftUI

/// The pages pushed on top of the course. The root is empty, so that the view underneath shows through.
struct LectureMediaStack<Page: View>: View {
    @Binding var paths: [LectureMediaPath]
    @ViewBuilder let page: (LectureMediaPath) -> Page

    var body: some View {
        NavigationStack(path: $paths) {
            Color.clear
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: LectureMediaPath.self) { path in
                    // Without a visibility here, which would outweigh the one of a page that hides its bars.
                    page(path)
                }
        }
    }
}
