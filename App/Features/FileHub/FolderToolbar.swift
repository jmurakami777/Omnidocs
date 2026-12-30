import StorageCore
import SwiftUI

struct FolderToolbar: ToolbarContent {
    @Environment(HubModel.self) private var hub
    @Environment(AppServices.self) private var services
    let model: FolderModel
    @Binding var dialog: FileDialog?
    @Binding var isImporting: Bool

    var body: some ToolbarContent {
        if model.isSelecting {
            selectionButtons
        } else {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let folder = model.folder {
                    Menu("Add", systemImage: "plus") {
                        Button("Add files", systemImage: "doc.badge.plus") { isImporting = true }
                        Button("New folder", systemImage: "folder.badge.plus") { dialog = .newFolder(folder) }
                            .keyboardShortcut("n", modifiers: [.command, .shift])
                        Section {
                            Button("New Word document", systemImage: "doc.text") { dialog = .newFile(.word, folder) }
                                .keyboardShortcut("n")
                            Button("New Excel file", systemImage: "tablecells") { dialog = .newFile(.sheet, folder) }
                            Button("New PowerPoint file", systemImage: "rectangle.on.rectangle") {
                                dialog = .newFile(.slides, folder)
                            }
                            Button("New form", systemImage: "list.bullet.clipboard") {
                                dialog = .newFile(.form, folder)
                            }
                        }
                    }
                }
                Menu("View", systemImage: "ellipsis.circle") { ViewMenu(model: model) }
            }
        }
    }

    @ToolbarContentBuilder private var selectionButtons: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(model.isEverythingSelected ? "Select none" : "Select all") { model.toggleEverything() }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") { model.stopSelecting() }
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Menu("Actions", systemImage: "ellipsis.circle") { FileMenu(items: model.selectedItems, dialog: $dialog) }
            Spacer()
            Button("Move", systemImage: "folder") { dialog = .move(model.selectedItems) }
            Spacer()
            Button("Delete", systemImage: "trash", role: .destructive) {
                let items = model.selectedItems
                model.stopSelecting()
                Task { await hub.moveToTrash(items) }
            }
        }
    }
}

private struct ViewMenu: View {
    @Environment(AppServices.self) private var services
    @Environment(HubModel.self) private var hub
    let model: FolderModel

    var body: some View {
        @Bindable var preferences = services.preferences
        @Bindable var model = model
        Button("Select", systemImage: "checkmark.circle") { model.startSelecting() }
        Picker("Show as", selection: $preferences.showsGrid) {
            Label("List", systemImage: "list.bullet").tag(false)
            Label("Pictures", systemImage: "square.grid.2x2").tag(true)
        }
        if !model.hasFixedOrder { SortMenu(preferences: preferences) }
        Menu("Filter", systemImage: "line.3.horizontal.decrease") {
            Toggle("Favourites", systemImage: "star", isOn: $model.filter.isFavourite)
            Section("Kind") {
                ForEach(model.kinds, id: \.self) { kind in
                    Toggle(kind.title, isOn: $model.filter.kinds.contains(kind))
                }
            }
            Section("Tags") {
                ForEach(hub.tags) { tag in Toggle(tag.name, isOn: $model.filter.tags.contains(tag.id)) }
            }
        }
    }
}

/// Choosing the same key again turns the order around.
struct SortMenu: View {
    let preferences: HubPreferences

    var body: some View {
        Section("Sort by") {
            ForEach(FileOrder.Key.allCases, id: \.self) { key in
                Button {
                    preferences.order = preferences.order.selecting(key)
                } label: {
                    let order = preferences.order
                    if order.key == key {
                        Label(key.title, systemImage: order.isAscending ? "chevron.up" : "chevron.down")
                    } else {
                        Text(key.title)
                    }
                }
            }
        }
    }
}

private extension FileOrder.Key {
    var title: String {
        switch self {
        case .name: "Name"
        case .date: "Date changed"
        case .size: "Size"
        case .kind: "Kind"
        }
    }
}

private extension Binding where Value: SetAlgebra & Sendable, Value.Element: Sendable {
    /// For a toggle that puts one element into a set or takes it out.
    func contains(_ element: Value.Element) -> Binding<Bool> {
        Binding<Bool> {
            wrappedValue.contains(element)
        } set: { isOn in
            if isOn { wrappedValue.insert(element) } else { wrappedValue.remove(element) }
        }
    }
}

/// Shows which filter is active, so that nobody misses a file without knowing why.
struct FilterBar: View {
    let model: FolderModel
    let tags: [Tag]

    var body: some View {
        if model.filter.isActive {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if model.filter.isFavourite { chip("Favourites", "star") { model.filter.isFavourite = false } }
                    ForEach(FileKind.allCases.filter(model.filter.kinds.contains), id: \.self) { kind in
                        chip(kind.title, "doc") { model.filter.kinds.remove(kind) }
                    }
                    ForEach(tags.filter { model.filter.tags.contains($0.id) }) { tag in
                        chip(tag.name, "tag") { model.filter.tags.remove(tag.id) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .background(.bar)
        }
    }

    private func chip(_ title: String, _ symbol: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(title)
                Image(systemName: "xmark").imageScale(.small)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Color.accentColor.opacity(0.14), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove filter \(title)")
    }
}
