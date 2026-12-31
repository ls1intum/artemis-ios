import Foundation
import SharedModels

@MainActor
@Observable
final class ReviewSourceSelection {
    struct Loaded {
        let reference: ReviewReference
        let commit: String
        let file: String
        let text: String
    }

    private(set) var loaded: Loaded?
    private(set) var loading = false
    private(set) var error: Error?
    /// All files of the commit, or nil until they are loaded.
    private(set) var files: [String]?
    private(set) var filesLoading = false
    private(set) var filesError: Error?
    private var requestID = UUID()
    private var filesRequestID = UUID()

    func clear() {
        requestID = UUID()
        loaded = nil
        loading = false
        error = nil
        filesRequestID = UUID()
        files = nil
        filesLoading = false
        filesError = nil
    }

    func loadFiles(participationID: Int, commit: String, service: any ReviewService) async {
        let request = UUID()
        filesRequestID = request
        filesError = nil
        filesLoading = true
        defer { if filesRequestID == request { filesLoading = false } }
        do {
            let loadedFiles = try await service.getSourceFiles(participationId: participationID, commit: commit)
            guard filesRequestID == request else { return }
            files = loadedFiles
        } catch {
            guard filesRequestID == request else { return }
            filesError = error
        }
    }

    /// Only the most recently requested file is kept, even if an earlier request finishes last.
    func load(file: String, reference: ReviewReference, commit: String, service: any ReviewService) async {
        let request = UUID()
        requestID = request
        loaded = nil
        error = nil
        loading = true
        defer { if requestID == request { loading = false } }
        do {
            let text = try await service.getSourceFile(participationId: reference.participationID, commit: commit, file: file)
            guard requestID == request, !Task.isCancelled else { return }
            loaded = Loaded(reference: reference, commit: commit, file: file, text: text)
        } catch {
            guard requestID == request else { return }
            self.error = error
        }
    }

    func highlight(for location: ReviewCodeLocation?) -> ReviewCodeLocation? {
        guard let loaded, let location, loaded.file == location.file else { return nil }
        return location
    }
}
