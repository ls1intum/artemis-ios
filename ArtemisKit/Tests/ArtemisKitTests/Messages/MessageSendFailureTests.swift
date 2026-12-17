import Common
import SharedModels
import SwiftUI
import XCTest
@testable import Messages
@testable import Navigation

@Observable
private final class SendState {
    var didFail = false
}

private actor Attempts {
    private(set) var count = 0

    func add() {
        count += 1
    }
}

/// A queued message whose sending fails shows its author and a button to send it again, also when its cell is
/// already on screen while the message is sent, as it always is. The button sends it again as often as it fails.
@MainActor
final class MessageSendFailureTests: XCTestCase {

    /// Passes the result of sending to the cell as `ConversationOfflineSection` does.
    private struct QueuedMessage: View {
        let conversationViewModel: ConversationViewModel
        let state: SendState
        /// A plain message, since nothing else of a cell may be red, such as the heart reaction of the stub's message.
        let message: Message = {
            var message = Message(id: 1)
            message.author = MessagesServiceStub.alice
            message.content = "Queued"
            return message
        }()

        var body: some View {
            MessageCell(
                conversationViewModel: conversationViewModel,
                message: .constant(.done(response: message)),
                conversationPath: nil,
                isHeaderVisible: state.didFail,
                roundBottomCorners: true,
                retryButtonAction: state.didFail ? {} : nil
            )
            .environment(\.isMessageOffline, true)
        }
    }

    func testFailedSendingOfAShownMessageOffersToSendItAgain() async throws {
        let conversationViewModel = try makeConversationViewModel()
        let state = SendState()
        let controller = UIHostingController(rootView: QueuedMessage(conversationViewModel: conversationViewModel, state: state)
            .environment(NavigationController()))
        let window = try makeTestWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        addTeardownBlock {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await waitUntil("the message is drawn") { pixels(of: controller.view, where: isDark) > 0 }
        XCTAssertEqual(pixels(of: controller.view, where: isRed), 0, "A message that is being sent offers no retry")

        state.didFail = true

        // The red "Failed to send" button is the only red of the cell.
        try await waitUntil("the cell offers to send the message again") { pixels(of: controller.view, where: isRed) > 0 }
    }

    func testAMessageThatFailsAgainCanBeSentAgain() async throws {
        let attempts = Attempts()
        let conversationViewModel = try makeConversationViewModel()
        let message = try conversationViewModel.messagesRepository.insertConversationOfflineMessage(
            host: "artemis.example", courseId: conversationViewModel.course.id, conversationId: 1, date: .distantPast, text: "queued")
        var service = DraftMessagesService(answer: { _ in .loading })
        service.send = { _ in
            await attempts.add()
            return .failure(error: UserFacingError(title: "The conversation no longer exists"))
        }
        let model = ConversationOfflineSectionModel(course: conversationViewModel.course,
                                                    conversation: conversationViewModel.conversation,
                                                    message: message,
                                                    messageQueue: [],
                                                    delegate: ConversationOfflineSectionModelDelegate(conversationViewModel),
                                                    messagesService: service,
                                                    sessionID: nil)
        await model.sendMessage()

        try XCTUnwrap(model.retryButtonAction)()
        try await waitUntil("the first retry ended") { model.task == nil }
        try XCTUnwrap(model.retryButtonAction, "A message that failed again still offers to send it again")()
        try await waitUntil("the second retry ended") { model.task == nil }

        let count = await attempts.count
        XCTAssertEqual(count, 3, "Every tap on the button sends the message again")
    }

    private func makeConversationViewModel() throws -> ConversationViewModel {
        try ConversationViewModel(
            course: MessagesServiceStub.course,
            conversation: MessagesServiceStub.conversation,
            messagesRepository: MessagesRepository(inMemory: true),
            messagesService: MessagesServiceStub(),
            skipLoadingData: true)
    }

    private func waitUntil(_ description: String,
                           file: StaticString = #filePath,
                           line: UInt = #line,
                           _ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while !condition() {
            guard clock.now < deadline else {
                XCTFail("Timed out waiting until \(description)", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Whether a pixel, in the RGBA order of `pixels(of:where:)`, is red.
    private func isRed(_ pixel: UnsafePointer<UInt8>) -> Bool {
        pixel[0] > 180 && pixel[1] < 90 && pixel[2] < 90
    }

    /// Whether a pixel is dark and opaque, as the text of the message is, and not just left transparent.
    private func isDark(_ pixel: UnsafePointer<UInt8>) -> Bool {
        pixel[0] < 160 && pixel[1] < 160 && pixel[2] < 160 && pixel[3] == 255
    }

    /// Counts the matching pixels of `view`, drawn into an 8-bit sRGB bitmap with RGBA order, so that the layout of the
    /// bytes does not depend on the format UIKit would choose.
    private func pixels(of view: UIView, where matches: (UnsafePointer<UInt8>) -> Bool) -> Int {
        view.layoutIfNeeded()
        let width = Int(view.bounds.width)
        let height = Int(view.bounds.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else {
            return 0
        }
        view.layer.render(in: context)
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else {
            return 0
        }
        return (0..<height).reduce(0) { count, y in
            count + (0..<width).count { x in matches(data + y * context.bytesPerRow + x * 4) }
        }
    }
}
