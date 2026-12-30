import ArchiveCore
import StorageCore
import SwiftUI

/// What can be done with one or several files.
struct FileMenu: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    let items: [FileItem]
    @Binding var dialog: FileDialog?

    var body: some View {
        Section {
            if let item = single {
                if item.isFolder, supportsMultipleWindows {
                    Button("Open in a new window", systemImage: "macwindow.badge.plus") { openWindow(value: item.path) }
                }
                Button("Information", systemImage: "info.circle") { dialog = .info(item) }
            }
            Button("Share", systemImage: "square.and.arrow.up", action: share)
        }
        Section {
            Button(
                isFavourite ? "Remove from favourites" : "Add to favourites",
                systemImage: isFavourite ? "star.slash" : "star"
            ) {
                Task { await hub.setFavourite(!isFavourite, for: items) }
            }
            Button("Tags", systemImage: "tag") { dialog = .tags(items) }
        }
        Section {
            if let item = single, hub.isInOpenFolder(item.path) {
                Button("Rename", systemImage: "pencil") { dialog = .rename(item) }
            }
            if items.allSatisfy({ hub.isInOpenFolder($0.path) }) {
                Button("Duplicate", systemImage: "plus.square.on.square") { Task { await hub.duplicate(items) } }
            }
            Button("Move", systemImage: "folder") { dialog = .move(items) }
            Button("Copy", systemImage: "doc.on.doc") { dialog = .copy(items) }
        }
        Section {
            if let item = single, !item.isFolder, ArchiveFormat.canOpen(fileExtension: item.typeName) {
                Button("Extract", systemImage: "arrow.up.bin") { extract(item) }
            }
            Button("Compress", systemImage: "archivebox") { dialog = .compress(items) }
            if ConversionDraft(items) != nil {
                Button("Convert", systemImage: "arrow.triangle.2.circlepath") { dialog = .convert(items) }
            }
            if PDFMergeDraft(items) != nil {
                Button("Merge into one PDF", systemImage: "doc.badge.plus") { dialog = .merge(items) }
            }
        }
        Section {
            Button("Delete", systemImage: "trash", role: .destructive) { Task { await hub.moveToTrash(items) } }
        }
    }

    private var single: FileItem? { items.count == 1 ? items[0] : nil }
    private var isFavourite: Bool { items.allSatisfy(\.isFavourite) }

    /// Next to the archive, if OmniDocs can write there.
    private func extract(_ item: FileItem) {
        let archive = hub.archive(item.path)
        if let folder = hub.folder(around: item.path) {
            Task { await hub.extract(nil, from: archive, to: folder) }
        } else {
            dialog = .extract(archive, nil)
        }
    }

    private func share() {
        Task {
            let files = await hub.urls(for: items)
            if !files.isEmpty { dialog = .share(files) }
        }
    }
}
