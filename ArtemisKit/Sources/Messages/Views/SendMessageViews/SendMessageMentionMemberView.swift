//
//  SendMessageMentionMemberView.swift
//
//
//  Created by Nityananda Zbil on 28.10.23.
//

import DesignLibrary
import SharedModels
import SwiftUI

struct SendMessageMentionMemberView: View {
    @State var viewModel: SendMessageMentionMemberViewModel

    @Bindable var sendMessageViewModel: SendMessageViewModel

    var body: some View {
        DataStateView(data: $viewModel.members) {
            if let candidate = sendMessageViewModel.searchMember().map(String.init) {
                await viewModel.search(loginOrName: candidate)
            }
        } content: { members in
            if members.isEmpty {
                if let candidate = sendMessageViewModel.searchMember().map(String.init) {
                    ContentUnavailableView.search(text: candidate)
                } else {
                    ContentUnavailableView(String(localized: .membersUnavailable), systemImage: "magnifyingglass")
                }
            } else {
                ScrollView {
                    // Inside of a bar, a scroll view does not stack its content by itself.
                    LazyVStack {
                        ForEach(members, id: \.login) { member in
                            HStack {
                                Button {
                                    sendMessageViewModel.replace(member: member)
                                } label: {
                                    Label(member.name ?? "", systemImage: "at")
                                }
                                .foregroundStyle(.secondary)
                                Spacer()
                            }
                            Divider()
                        }
                    }
                }
                .contentMargins([.horizontal, .top], .l, for: .scrollContent)
            }
        }
        .task(id: sendMessageViewModel.editor.completion) {
            if let candidate = sendMessageViewModel.searchMember().map(String.init) {
                await viewModel.search(loginOrName: candidate)
            }
        }
    }
}
