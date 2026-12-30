import StorageCore
import SwiftUI

/// The files in one folder or collection, as a list or a grid.
struct FolderScreen: View {
    @Environment(HubModel.self) private var hub
    @Environment(AppServices.self) private var services
    @State private var model: FolderModel
    @State private var dialog: FileDialog?
    @State private var isImporting = false

    init(source: FolderModel.Source, services: AppServices) {
        _model = State(initialValue: FolderModel(
            source: source, library: services.library, order: services.preferences.order
        ))
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.desk)
            .safeAreaInset(edge: .top, spacing: 0) { FilterBar(model: model, tags: hub.tags) }
            .fileDropTarget(model.folder)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(model.folder?.isRoot == false ? .inline : .large)
            .navigationBarBackButtonHidden(model.isSelecting)
            .toolbar { FolderToolbar(model: model, dialog: $dialog, isImporting: $isImporting) }
            .searchable(text: $model.filter.text, prompt: model.folder == nil ? "Filter by name" : "Names and texts")
            .searchScopes($model.scope) {
                if model.folder != nil {
                    Text("This folder").tag(FolderModel.Scope.folder)
                    Text("All files").tag(FolderModel.Scope.everywhere)
                }
            }
            .fileDialogs($dialog)
            .fileImporter(
                isPresented: $isImporting, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true,
                onCompletion: add
            )
            .task { await model.follow() }
            .task(id: model.request) { await model.search() }
            .onChange(of: services.preferences.order) { _, order in model.order = order }
    }

    private var title: String {
        guard !model.isSelecting else {
            return model.selectedItems.isEmpty ? "Select items" : "\(model.selectedItems.count) selected"
        }
        return switch model.source {
        case .folder(let path): hub.title(of: .folder(path))
        case .collection(let collection): hub.title(of: .collection(collection))
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label("This folder cannot be shown", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try again") { Task { await model.load() } }
            }
        case .loaded where model.isSearching:
            if model.hasFoundNothing {
                ContentUnavailableView.search(text: model.filter.text)
            } else {
                FileList(model: model, dialog: $dialog)
            }
        case .loaded where model.isEmpty:
            EmptyFolder(source: model.source) { isImporting = true }
        case .loaded where model.visibleItems.isEmpty && !model.isArranging:
            ContentUnavailableView {
                Label("Nothing fits the filter", systemImage: "line.3.horizontal.decrease")
            } actions: {
                Button("Remove the filter") { model.filter = FileFilter() }
            }
        case .loaded:
            if services.preferences.showsGrid {
                FileGrid(model: model, dialog: $dialog)
            } else {
                FileList(model: model, dialog: $dialog)
            }
        }
    }

    private func add(_ result: Result<[URL], any Error>) {
        guard let folder = model.folder else { return }
        switch result {
        case .success(let files): Task { await hub.add(files, to: folder) }
        case .failure(let error): hub.report(error)
        }
    }
}

private struct EmptyFolder: View {
    let source: FolderModel.Source
    let add: () -> Void

    var body: some View {
        switch source {
        case .folder:
            ContentUnavailableView {
                Label("This folder is empty", systemImage: "folder")
            } description: {
                Text("Add files from the Files app, or drop them here.")
            } actions: {
                Button("Add files", action: add).buttonStyle(.borderedProminent)
            }
        case .collection(.recents):
            ContentUnavailableView(
                "No recent files", systemImage: "clock", description: Text("Files you open are listed here.")
            )
        case .collection(.favourites):
            ContentUnavailableView(
                "No favourites yet", systemImage: "star",
                description: Text("Hold a file and choose \"Add to favourites\".")
            )
        case .collection(.tag):
            ContentUnavailableView(
                "No files with this tag", systemImage: "tag", description: Text("Hold a file and choose \"Tags\".")
            )
        }
    }
}
