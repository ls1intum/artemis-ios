import SwiftUI

private struct ResultScorePrecisionKey: EnvironmentKey {
    static let defaultValue = 1
}

extension EnvironmentValues {
    /// Number of decimals of scores, as configured by the course.
    var resultScorePrecision: Int {
        get { self[ResultScorePrecisionKey.self] }
        set { self[ResultScorePrecisionKey.self] = newValue }
    }
}
