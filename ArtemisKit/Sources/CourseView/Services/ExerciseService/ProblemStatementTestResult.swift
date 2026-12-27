/// Whether a test passed that a task or a diagram of the problem statement refers to.
struct ProblemStatementTestResult: Encodable, Equatable, Sendable {
    let testId: Int
    let testName: String
    let passed: Bool
}
