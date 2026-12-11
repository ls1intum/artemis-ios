import Common
import XCTest
@testable import Messages

@MainActor
final class MessageAttachmentViewModelTests: XCTestCase {
    private let url = URL(string: "https://artemis.example.org/api/core/files/attachment-test/example.pdf")!

    func testDownloadedBytesAreWrittenUnchangedToThePreviewFile() async throws {
        let bytes = Data([0x25, 0x50, 0x44, 0x46, 0xFF, 0xFE, 0x00, 0x80])
        let viewModel = MessageAttachmentViewModel(url: url, messagesService: DraftMessagesService(answer: { _ in .loading }, downloadResponse: .done(response: bytes)))

        await viewModel.loadAttachmentUrl()

        let previewURL = try XCTUnwrap(viewModel.attachmentUrl.value)
        defer { try? FileManager.default.removeItem(at: previewURL) } // The file is a temporary test artifact.
        XCTAssertEqual(previewURL.lastPathComponent, "example.pdf")
        XCTAssertEqual(try Data(contentsOf: previewURL), bytes)
    }

    func testFailedDownloadShowsTheErrorInsteadOfAFile() async {
        let error = UserFacingError(title: "Not found")
        let viewModel = MessageAttachmentViewModel(url: url, messagesService: DraftMessagesService(answer: { _ in .loading }, downloadResponse: .failure(error: error)))

        await viewModel.loadAttachmentUrl()

        if case .failure(let shown) = viewModel.attachmentUrl {
            XCTAssertEqual(shown.title, "Not found")
        } else {
            XCTFail("Expected a failure, got \(viewModel.attachmentUrl)")
        }
    }
}
