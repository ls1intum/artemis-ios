import SwiftUI

extension View {
    /// Reports whether a noticeable part of the view lies below the visible area of the scroll view around it.
    func onHiddenContentBelow(action: @escaping (Bool) -> Void) -> some View {
        onGeometryChange(for: Bool.self) { proxy in
            guard let visibleArea = proxy.bounds(of: .scrollView) else {
                return false
            }
            return proxy.size.height - visibleArea.maxY > 120
        } action: { isHidden in
            action(isHidden)
        }
    }
}
