import Common
import SharedModels
@testable import Iris

/// A choice the stub received.
struct SolutionChoiceRequest: Equatable {
    let sessionId: Int
    let messageId: Int
    let choice: IrisSolutionChoice
}

@MainActor
final class IrisChatHttpServiceStub: IrisChatHttpService {
    var messages: DataState<[IrisMessageResponseDTO]>
    var choiceResult: DataState<IrisMessageResponseDTO> = .loading
    var onChoose: (() async -> Void)?
    private(set) var choices: [SolutionChoiceRequest] = []
    var session: DataState<IrisSession>?
    var materialVersion: DataState<DTO.LectureUnitMaterialVersions> = .loading
    var onMaterialVersion: (() async -> Void)?
    private(set) var materialVersionRequests: [Int] = []

    private let unused = UserFacingError(title: "Not used by these tests")

    init(messages: [IrisMessageResponseDTO]) {
        self.messages = .done(response: messages)
    }

    // A main actor method has to say so to witness an async requirement, or it counts as nonisolated.
    @MainActor
    func getMessages(sessionId: Int) async -> DataState<[IrisMessageResponseDTO]> {
        messages
    }

    @MainActor
    func chooseSolution(sessionId: Int, messageId: Int, choice: IrisSolutionChoice) async -> DataState<IrisMessageResponseDTO> {
        choices.append(SolutionChoiceRequest(sessionId: sessionId, messageId: messageId, choice: choice))
        await onChoose?()
        return choiceResult
    }

    func getCurrentOrCreateSession(mode: IrisChatMode, entityId: Int) async -> DataState<IrisSession> {
        .failure(error: unused)
    }

    func createSession(courseId: Int) async -> DataState<IrisSession> {
        .failure(error: unused)
    }

    func getChatSessions(courseId: Int) async -> DataState<[IrisSessionDTO]> {
        .failure(error: unused)
    }

    @MainActor
    func getChatSession(courseId: Int, sessionId: Int) async -> DataState<IrisSession> {
        session ?? .failure(error: unused)
    }

    func getSessionAndMessageCount() async -> DataState<IrisSessionCountDTO> {
        .failure(error: unused)
    }

    func deleteAllSessions() async -> NetworkResponse {
        .loading
    }

    func deleteSession(sessionId: Int) async -> NetworkResponse {
        .loading
    }

    func sendMessage(sessionId: Int, request: IrisMessageRequestDTO) async -> DataState<IrisMessageResponseDTO> {
        .failure(error: unused)
    }

    func resendMessage(sessionId: Int, messageId: Int) async -> DataState<IrisMessageResponseDTO> {
        .failure(error: unused)
    }

    func rateMessage(sessionId: Int, messageId: Int, helpful: Bool) async -> DataState<IrisMessageResponseDTO> {
        .failure(error: unused)
    }

    @MainActor
    func getMaterialVersion(unitId: Int) async -> DataState<DTO.LectureUnitMaterialVersions> {
        materialVersionRequests.append(unitId)
        await onMaterialVersion?()
        return materialVersion
    }
}
