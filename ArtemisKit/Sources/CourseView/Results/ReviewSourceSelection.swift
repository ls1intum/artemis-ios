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
    private var requestID = UUID()

    func clear() {
        requestID = UUID()
        loaded = nil
        loading = false
        error = nil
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
