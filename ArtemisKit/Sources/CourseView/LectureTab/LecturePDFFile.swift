import SwiftUI
import UniformTypeIdentifiers

/// A downloaded PDF that the user saves in Files. The app never opens a document from there.
struct LecturePDFFile: FileDocument {
    static let readableContentTypes = [UTType.pdf]

    private let url: URL

    init(url: URL) {
        self.url = url
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.featureUnsupported)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url)
    }
}
