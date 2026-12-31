//
//  File.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 24.12.24.
//

import Common
import DesignLibrary
import Navigation
import SharedModels
import SwiftUI

struct MessageAttachmentSheet: View {
    @Environment(\.dismiss) var dismiss
    @State var viewModel: MessageAttachmentViewModel
    private let origin: ShareOrigin

    init(url: URL, conversation: Conversation) {
        self.origin = conversation.shareOrigin(of: url)
        self._viewModel = State(initialValue: .init(url: url))
    }

    var body: some View {
        NavigationStack {
            DataStateView(data: $viewModel.attachmentUrl) {
                await viewModel.loadAttachmentUrl()
            } content: { fileUrl in
                QuickLookController(url: fileUrl, showsShareButton: false)
                    .background(Color(uiColor: .secondarySystemBackground))
            }
            .navigationTitle(.attachment)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let fileUrl = viewModel.attachmentUrl.value {
                    ToolbarItem(placement: .topBarLeading) {
                        GuardedShareButton(file: fileUrl, origin: origin)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(.done) {
                        dismiss()
                    }
                }
            }
        }
        .task {
            viewModel.attachmentUrl = .loading
            await viewModel.loadAttachmentUrl()
        }
    }
}
