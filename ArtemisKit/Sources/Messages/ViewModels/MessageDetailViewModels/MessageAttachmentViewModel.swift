//
//  MessageAttachmentViewModel.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 24.12.24.
//

import Common
import Foundation

@MainActor
@Observable
class MessageAttachmentViewModel {
    private let url: URL
    private let messagesService: MessagesService
    var attachmentUrl: DataState<URL> = .loading

    init(url: URL, messagesService: MessagesService = MessagesServiceFactory.shared) {
        self.url = url
        self.messagesService = messagesService
    }

    func loadAttachmentUrl() async {
        switch await messagesService.downloadFile(at: url) {
        case .done(let data):
            do {
                let suggestedFilename = url.lastPathComponent
                let previewURL = FileManager.default.temporaryDirectory.appendingPathComponent(suggestedFilename)
                try data.write(to: previewURL, options: .atomic)   // atomic option overwrites it if needed
                attachmentUrl = .done(response: previewURL)
            } catch {
                attachmentUrl = .failure(error: UserFacingError(title: error.localizedDescription))
            }
        case .failure(let error):
            attachmentUrl = .failure(error: error)
        case .loading:
            attachmentUrl = .loading
        }
    }
}
