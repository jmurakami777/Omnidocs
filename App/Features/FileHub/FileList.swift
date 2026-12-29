import StorageCore
import SwiftUI
import TextCore

/// Files as lines. With enough room there is a column for each detail, and a tap on its title sorts.
struct FileList: View {
    @Environment(HubModel.self) private var hub
    @Environment(AppServices.self) private var services
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize
    let model: FolderModel
    @Binding var dialog: FileDialog?

    var body: some View {
        @Bindable var preferences = services.preferences
        List {
            if !model.isSearching || !model.visibleItems.isEmpty {
                Section {
                    ForEach(model.visibleItems) { item in line(item, showsPlace: model.folder == nil) }
                } header: {
                    if isWide { ColumnTitles(order: $preferences.order).disabled(model.hasFixedOrder) }
                }
                .listRowBackground(Theme.paper)
            }
            if model.isSearching {
                Section {
                    ForEach(model.found, id: \.item.path) { hit in line(hit.item, hit.excerpt, showsPlace: true) }
                } header: {
                    if !model.found.isEmpty { Text("Other folders and texts").textCase(nil) }
                } footer: {
                    SearchStatus(results: model.results, problem: model.searchProblem)
                }
                .listRowBackground(Theme.paper)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { await model.load() }
    }

    private var isWide: Bool { width == .regular && !textSize.isAccessibilitySize }

    private func line(_ item: FileItem, _ excerpt: Excerpt? = nil, showsPlace: Bool) -> some View {
        FileButton(item: item, excerpt: excerpt, model: model, dialog: $dialog) {
            FileLine(
                item: item, isWide: isWide, place: showsPlace ? hub.placeName(of: item.path) : nil,
                isSelected: model.isSelecting ? model.selection.contains(item.path) : nil, excerpt: excerpt
            )
        }
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) { Task { await hub.moveToTrash([item]) } }
            Button("Move", systemImage: "folder") { dialog = .move([item]) }.tint(.indigo)
        }
        .swipeActions(edge: .leading) {
            let isFavourite = item.isFavourite
            Button(isFavourite ? "Remove star" : "Favourite", systemImage: isFavourite ? "star.slash" : "star") {
                Task { await hub.setFavourite(!isFavourite, for: [item]) }
            }
            .tint(Theme.star)
        }
    }
}

/// Everything a file does in a list or a grid: a tap opens or selects it, holding it shows the menu,
/// it can be dragged, and folders accept what is dropped on them.
struct FileButton<Content: View>: View {
    @Environment(HubModel.self) private var hub
    let item: FileItem
    /// Where the searched words are in the file.
    var excerpt: Excerpt?
    let model: FolderModel
    @Binding var dialog: FileDialog?
    @ViewBuilder let content: Content

    var body: some View {
        Button {
            if model.isSelecting {
                model.toggle(item)
            } else {
                Task { await hub.open(item) }
            }
        } label: {
            content.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenDescription)
        .accessibilityValue(excerpt?.text ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(item.name)
        .contextMenu {
            if !model.isSelecting {
                if let folder = item.path.parent, folder != model.folder, hub.isInOpenFolder(item.path) {
                    Button("Show in its folder", systemImage: "folder") { hub.push(.folder(folder)) }
                }
                FileMenu(items: [item], dialog: $dialog)
                Button("Select", systemImage: "checkmark.circle") { model.startSelecting(item) }
            }
        }
        .onDrag { FileDrag.provider(for: item, library: hub.library) }
        .fileDropTarget(item.isFolder ? item.path : nil)
    }

    private var isSelected: Bool { model.isSelecting && model.selection.contains(item.path) }
}

private enum ColumnWidth {
    static let kind: CGFloat = 72
    static let size: CGFloat = 88
    static let date: CGFloat = 168
}

struct ColumnTitles: View {
    @Binding var order: FileOrder

    var body: some View {
        HStack(spacing: 12) {
            title("Name", .name).frame(maxWidth: .infinity, alignment: .leading)
            title("Kind", .kind).frame(width: ColumnWidth.kind, alignment: .leading)
            title("Size", .size).frame(width: ColumnWidth.size, alignment: .trailing)
            title("Changed", .date).frame(width: ColumnWidth.date, alignment: .trailing)
        }
        .textCase(nil)
    }

    private func title(_ text: String, _ key: FileOrder.Key) -> some View {
        let isActive = order.key == key
        return Button {
            order = order.selecting(key)
        } label: {
            HStack(spacing: 4) {
                Text(text)
                Image(systemName: order.isAscending ? "chevron.up" : "chevron.down")
                    .imageScale(.small)
                    .opacity(isActive ? 1 : 0)
            }
            .font(.subheadline.weight(isActive ? .semibold : .regular))
            .foregroundStyle(isActive ? Color.accentColor : Theme.quiet)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(text.lowercased())")
        .accessibilityValue(isActive ? (order.isAscending ? "ascending" : "descending") : "")
    }
}

struct FileLine: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let item: FileItem
    let isWide: Bool
    /// For lists with files from several folders.
    var place: String?
    /// Nil while nothing is being selected.
    let isSelected: Bool?
    /// For a file in an archive that needs a password.
    var isProtected = false
    /// Where the searched words are in the file.
    var excerpt: Excerpt?

    var body: some View {
        HStack(spacing: 14) {
            if let isSelected { SelectionMark(isOn: isSelected) }
            FileIcon(item, width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.body.weight(item.isFolder ? .medium : .regular))
                    .lineLimit(isLarge ? 4 : 2)
                    .truncationMode(.middle)
                if let detail = place ?? (isWide ? nil : item.shortDetail) {
                    Text(detail).font(.footnote).foregroundStyle(Theme.quiet).lineLimit(isLarge ? 3 : 1)
                }
                if let excerpt {
                    Text(excerpt.styled).font(.footnote).foregroundStyle(Theme.quiet).lineLimit(isLarge ? 6 : 3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isProtected { Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Theme.quiet) }
            FileMarksView(item: item)
            if isWide { columns }
        }
        .padding(.vertical, 5)
    }

    private var isLarge: Bool { textSize.isAccessibilitySize }

    private var columns: some View {
        Group {
            Text(item.typeName).frame(width: ColumnWidth.kind, alignment: .leading)
            Text(item.sizeText).monospacedDigit().frame(width: ColumnWidth.size, alignment: .trailing)
            Text(item.dateText).monospacedDigit().frame(width: ColumnWidth.date, alignment: .trailing)
        }
        .font(.subheadline)
        .foregroundStyle(Theme.quiet)
        .lineLimit(1)
    }
}

struct SelectionMark: View {
    let isOn: Bool

    var body: some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isOn ? Color.accentColor : Theme.quiet)
    }
}

/// Star, tags and the sign for a file that is still in the cloud.
struct FileMarksView: View {
    let item: FileItem

    var body: some View {
        HStack(spacing: 6) {
            if !item.isDownloaded { Image(systemName: "icloud.and.arrow.down").foregroundStyle(Theme.quiet) }
            if item.isFavourite { Image(systemName: "star.fill").foregroundStyle(Theme.star) }
            HStack(spacing: -3) {
                ForEach(item.tags) { tag in
                    Circle()
                        .fill(tag.color.color)
                        .frame(width: 11, height: 11)
                        .overlay { Circle().stroke(Theme.paper, lineWidth: 1.5) }
                }
            }
        }
        .font(.footnote)
    }
}
