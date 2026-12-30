import StorageCore
import SwiftUI

/// Lets the user choose the folder that files are moved or copied to.
struct DestinationPicker: View {
    enum Purpose {
        case move, copy

        var verb: String { self == .move ? "Move" : "Copy" }
    }

    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    @State private var path = [FilePath()]
    let items: [FileItem]
    let purpose: Purpose

    var body: some View {
        NavigationStack(path: $path) {
            List {
                NavigationLink(value: FilePath()) { Label("Files", systemImage: "folder") }
                ForEach(hub.folders) { place in
                    NavigationLink(value: place.path) { Label(place.name, systemImage: "folder.badge.person.crop") }
                }
            }
            .navigationTitle("\(purpose.verb) to")
            .navigationDestination(for: FilePath.self) { folder in
                DestinationFolder(folder: folder, library: hub.library, verb: purpose.verb) { choose(folder) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func choose(_ folder: FilePath) {
        let paths = items.map(\.path)
        dismiss()
        Task {
            switch purpose {
            case .move: await hub.move(paths, to: folder)
            case .copy: await hub.copy(paths, to: folder)
            }
        }
    }
}

private struct DestinationFolder: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    @State private var model: FolderModel
    @State private var isNaming = false
    @State private var newName = ""
    let folder: FilePath
    let verb: String
    let choose: () -> Void

    init(folder: FilePath, library: any FileLibrary, verb: String, choose: @escaping () -> Void) {
        self.folder = folder
        self.verb = verb
        self.choose = choose
        let model = FolderModel(source: .folder(folder), library: library)
        model.filter.kinds = [.folder]
        _model = State(initialValue: model)
    }

    var body: some View {
        List(model.visibleItems) { item in
            NavigationLink(value: item.path) {
                Label { Text(item.name) } icon: { FileIcon(kind: .folder, width: 24) }
            }
        }
        .overlay {
            if case .failed(let message) = model.state {
                ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
            } else if model.state == .loaded, model.visibleItems.isEmpty {
                ContentUnavailableView("No folders in here", systemImage: "folder")
            }
        }
        .navigationTitle(hub.title(of: .folder(folder)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("\(verb) here", action: choose) }
            ToolbarItem(placement: .bottomBar) {
                Button("New folder", systemImage: "folder.badge.plus") { isNaming = true }
                    .labelStyle(.titleAndIcon)
            }
        }
        .alert("New folder", isPresented: $isNaming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                Task {
                    await hub.createFolder(named: newName, in: folder)
                    newName = ""
                }
            }
        }
        .task { await model.follow() }
    }
}
