import ArchiveCore
import StorageCore
import SwiftUI

/// One folder inside an archive. Looking around extracts nothing.
struct ArchiveScreen: View {
    @Environment(HubModel.self) private var hub
    @Environment(AppServices.self) private var services
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var list = ArchiveFolderModel()
    @State private var dialog: FileDialog?
    @State private var isAddingParts = false
    let archive: ArchiveModel
    /// Nil for the top level.
    let folder: ArchiveTree.Node.ID?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.desk)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .searchable(text: $list.text, prompt: "Filter by name")
            .fileDialogs($dialog)
            .fileImporter(
                isPresented: $isAddingParts, allowedContentTypes: [.item], allowsMultipleSelection: true,
                onCompletion: add
            )
            .onChange(of: services.preferences.order, initial: true) { _, order in list.order = order }
            .task(id: archive.version) {
                await archive.load()
                await list.show(archive.tree.children(of: folder))
            }
    }

    private var title: String {
        guard list.isSelecting else { return hub.title(of: .archive(archive, folder: folder)) }
        return list.selection.isEmpty ? "Select items" : "\(list.selectedNodes.count) selected"
    }

    private var isWide: Bool { width == .regular && !textSize.isAccessibilitySize }

    @ViewBuilder private var content: some View {
        switch archive.state {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label("This archive cannot be shown", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                tryAgain
            }
        case .incomplete(let message):
            ContentUnavailableView {
                Label("A part is missing", systemImage: "puzzlepiece")
            } description: {
                Text(message)
            } actions: {
                if archive.file != nil {
                    Button("Choose the other parts") { isAddingParts = true }.buttonStyle(.borderedProminent)
                }
                tryAgain
            }
        case .open where list.isEmpty:
            ContentUnavailableView("Nothing here", systemImage: "archivebox", description: rejected.map { Text($0) })
        case .open where list.isLoaded && list.visibleLines.isEmpty && !list.isArranging:
            ContentUnavailableView {
                Label("Nothing fits the filter", systemImage: "line.3.horizontal.decrease")
            } actions: {
                Button("Remove the filter") { list.text = "" }
            }
        case .open:
            lines
        }
    }

    private var tryAgain: some View {
        Button("Try again") { Task { await archive.load() } }
    }

    // MARK: List

    private var lines: some View {
        @Bindable var preferences = services.preferences
        return List {
            Section {
                ForEach(list.visibleLines) { line in button(line) }
            } header: {
                if isWide { ColumnTitles(order: $preferences.order) }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if list.hiddenCount > 0 {
                        Text("""
                        Only the first \(list.visibleLines.count.formatted()) items are shown. \
                        Filter by name to find the other \(list.hiddenCount.formatted()).
                        """)
                    }
                    if folder == nil { Text(summary) }
                }
            }
            .listRowBackground(Theme.paper)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private func button(_ line: ArchiveFolderModel.Line) -> some View {
        let isSelected = list.selection.contains(line.id)
        return Button {
            if list.isSelecting { list.toggle(line) } else { Task { await hub.open(line.node, in: archive) } }
        } label: {
            FileLine(
                item: line.file, isWide: isWide, isSelected: list.isSelecting ? isSelected : nil,
                isProtected: line.node.isProtected
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.file.spokenDescription + (line.node.isProtected ? ", protected" : ""))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(line.node.name)
        .contextMenu {
            if !list.isSelecting {
                actions([line.node])
                Button("Select", systemImage: "checkmark.circle") { list.startSelecting(line) }
            }
        }
    }

    private var summary: String {
        let tree = archive.tree
        let files = tree.fileCount == 1 ? "1 file" : "\(tree.fileCount) files"
        let size = tree.size.formatted(.byteCount(style: .file))
        let protection = tree.isProtected ? ", protected with a password" : ""
        return ["\(files), \(size)\(protection).", rejected].compactMap { $0 }.joined(separator: " ")
    }

    /// Nothing is left out silently.
    private var rejected: String? {
        guard folder == nil, !archive.tree.rejected.isEmpty else { return nil }
        let count = archive.tree.rejected.count
        let entries = count == 1 ? "1 entry is" : "\(count) entries are"
        return "\(entries) left out: links, or names that lead out of the archive."
    }

    // MARK: Actions

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if list.isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                Button(list.isEverythingSelected ? "Select none" : "Select all") { list.toggleEverything() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { list.stopSelecting() }
            }
            ToolbarItem(placement: .bottomBar) {
                Menu("Extract or share", systemImage: "arrow.up.bin") { actions(list.selectedNodes) }
                    .labelStyle(.titleAndIcon)
                    .disabled(list.selectedNodes.isEmpty)
            }
        } else if archive.state == .open, !archive.tree.isEmpty {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu("Extract", systemImage: "arrow.up.bin") { extractButtons(nil, name: "Extract everything") }
                Menu("View", systemImage: "ellipsis.circle") {
                    Button("Select", systemImage: "checkmark.circle") { list.startSelecting() }
                    SortMenu(preferences: services.preferences)
                    if archive.nameEncoding != nil { encodingMenu }
                }
            }
        }
    }

    @ViewBuilder private func actions(_ nodes: [ArchiveTree.Node]) -> some View {
        extractButtons(nodes, name: "Extract")
        Button("Share", systemImage: "square.and.arrow.up") { share(nodes) }
    }

    /// Nil means everything.
    @ViewBuilder private func extractButtons(_ nodes: [ArchiveTree.Node]?, name: String) -> some View {
        if let target = hub.folder(around: archive.file) {
            Button(name, systemImage: "arrow.up.bin") {
                list.stopSelecting()
                Task { await hub.extract(nodes, from: archive, to: target) }
            }
        }
        Button("\(name) to a folder", systemImage: "folder") { dialog = .extract(archive, nodes) }
    }

    private func add(_ parts: Result<[URL], any Error>) {
        switch parts {
        case .success(let files): Task { await hub.add(files, to: archive) }
        case .failure(let error): hub.report(error)
        }
    }

    private func share(_ nodes: [ArchiveTree.Node]) {
        Task {
            await hub.attempt {
                let copy = try await archive.copy(nodes)
                dialog = .share(copy.items, copy)
            }
        }
    }

    private var encodingMenu: some View {
        let encoding = Binding<NameEncoding> {
            archive.nameEncoding ?? .unicode
        } set: { encoding in
            Task { await hub.show(encoding, in: archive) }
        }
        return Picker("Names look wrong", systemImage: "character.bubble", selection: encoding) {
            ForEach(NameEncoding.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
    }
}
