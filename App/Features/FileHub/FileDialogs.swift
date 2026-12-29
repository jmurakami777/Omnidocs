import StorageCore
import SwiftUI

/// Something the user has to choose or type before work on files can start.
enum FileDialog: Hashable, Identifiable {
    case newFolder(FilePath)
    case rename(FileItem)
    case move([FileItem])
    case copy([FileItem])
    case tags([FileItem])
    case info(FileItem)
    case share([URL])

    var id: Self { self }

    /// The others are sheets.
    var asksForAName: Bool {
        switch self {
        case .newFolder, .rename: true
        default: false
        }
    }

    /// The extension stays out of the way. It is added again after renaming.
    var suggestedName: String {
        guard case .rename(let item) = self else { return "" }
        return item.isFolder ? item.name : FileName.split(item.name).stem
    }
}

extension View {
    func fileDialogs(_ dialog: Binding<FileDialog?>) -> some View {
        modifier(FileDialogs(dialog: dialog))
    }
}

private struct FileDialogs: ViewModifier {
    @Environment(HubModel.self) private var hub
    @Binding var dialog: FileDialog?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .sheet(item: sheet) { sheet in view(for: sheet) }
            .alert(nameTitle, isPresented: isNaming, presenting: dialog) { dialog in
                TextField("Name", text: $name)
                    .accessibilityIdentifier("name")
                Button("Cancel", role: .cancel) {}
                Button("Save") { Task { await save(dialog) } }
                    .keyboardShortcut(.defaultAction)
            }
            .onChange(of: dialog) { _, dialog in
                if let dialog, dialog.asksForAName { name = dialog.suggestedName }
            }
    }

    private var sheet: Binding<FileDialog?> {
        Binding { dialog?.asksForAName == false ? dialog : nil } set: { dialog = $0 }
    }

    private var isNaming: Binding<Bool> {
        Binding { dialog?.asksForAName == true } set: { if !$0 { dialog = nil } }
    }

    private var nameTitle: String {
        if case .rename = dialog { "Rename" } else { "New folder" }
    }

    private func save(_ dialog: FileDialog) async {
        switch dialog {
        case .newFolder(let folder): await hub.createFolder(named: name, in: folder)
        case .rename(let item): await hub.rename(item, to: name)
        default: break
        }
    }

    @ViewBuilder private func view(for sheet: FileDialog) -> some View {
        switch sheet {
        case .move(let items): DestinationPicker(items: items, purpose: .move)
        case .copy(let items): DestinationPicker(items: items, purpose: .copy)
        case .tags(let items): TagPicker(items: items)
        case .info(let item): InformationView(item: item)
        case .share(let files): ShareSheet(files: files).presentationDetents([.medium, .large])
        case .newFolder, .rename: EmptyView()
        }
    }
}
