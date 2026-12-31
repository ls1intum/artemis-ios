import SwiftUI

/// The files of the assessed commit, so that the code can be read without choosing feedback first.
struct ReviewFileList: View {
    let selection: ReviewSourceSelection
    let load: () async -> Void
    let open: (String) async -> Void

    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            if let files = selection.files {
                if files.isEmpty {
                    Text(.reviewNoFiles).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(files, id: \.self) { file in
                    Button {
                        isExpanded = false
                        Task { await open(file) }
                    } label: {
                        Text(file)
                            .font(.callout.monospaced())
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .accessibilityAddTraits(selection.loaded?.file == file ? .isSelected : [])
                }
            } else if selection.filesLoading {
                ProgressView()
            } else if let error = selection.filesError {
                Text(ReviewError.message(for: error)).foregroundStyle(.secondary)
                Button(.retry) { Task { await load() } }
            }
        } label: {
            Text(.reviewFiles)
        }
        .onChange(of: isExpanded) {
            if isExpanded, selection.files == nil, !selection.filesLoading {
                Task { await load() }
            }
        }
    }
}
