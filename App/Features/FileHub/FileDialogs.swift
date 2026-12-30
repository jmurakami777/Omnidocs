import ArchiveCore
import StorageCore
import SwiftUI

/// Something the user has to choose or type before work on files can start.
enum FileDialog: Hashable, Identifiable {
    case newFolder(FilePath)
    case newFile(FileKind, FilePath)
    case rename(FileItem)
    case move([FileItem])
    case copy([FileItem])
    case tags([FileItem])
    case info(FileItem)
    case compress([FileItem])
    case convert([FileItem])
    /// Several PDF files.
    case merge([FileItem])
    /// Items from one folder of an archive. Nil means everything.
    case extract(ArchiveModel, [ArchiveTree.Node]?)
    /// Files from an archive exist only as long as the copy is held here.
    case share([URL], TemporaryCopy? = nil)

    var id: Self { self }

    /// The others are sheets.
    var asksForAName: Bool {
        switch self {
        case .newFolder, .newFile, .rename: true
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
    /// What the user has decided in a sheet. It starts when the sheet has left the screen, because the work may
    /// have to ask something itself.
    @State private var work: (@MainActor () async -> Void)?

    func body(content: Content) -> some View {
        content
            .sheet(item: sheet, onDismiss: startWork) { sheet in view(for: sheet) }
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
        switch dialog {
        case .rename: "Rename"
        case .newFile(.form, _): "New form"
        case .newFile(.sheet, _): "New Excel file"
        case .newFile(.slides, _): "New PowerPoint file"
        case .newFile: "New Word document"
        default: "New folder"
        }
    }

    private func startWork() {
        guard let work else { return }
        self.work = nil
        Task { await work() }
    }

    private func save(_ dialog: FileDialog) async {
        switch dialog {
        case .newFolder(let folder): await hub.createFolder(named: name, in: folder)
        case .newFile(.form, let folder): await hub.createForm(named: name, in: folder)
        case .newFile(.sheet, let folder): await hub.createWorkbook(named: name, in: folder)
        case .newFile(.slides, let folder): await hub.createPresentation(named: name, in: folder)
        case .newFile(_, let folder): await hub.createWordFile(named: name, in: folder)
        case .rename(let item): await hub.rename(item, to: name)
        default: break
        }
    }

    @ViewBuilder private func view(for sheet: FileDialog) -> some View {
        switch sheet {
        case .move(let items):
            DestinationPicker(verb: "Move") { folder in work = { await hub.move(items.map(\.path), to: folder) } }
        case .copy(let items):
            DestinationPicker(verb: "Copy") { folder in work = { await hub.copy(items.map(\.path), to: folder) } }
        case .extract(let archive, let nodes):
            DestinationPicker(verb: "Extract") { folder in
                work = { await hub.extract(nodes, from: archive, to: folder) }
            }
        case .compress(let items):
            CompressionView(items: items) { draft in work = { await hub.compress(items, draft) } }
        case .convert(let items):
            if let draft = ConversionDraft(items) {
                ConversionView(draft: draft) { draft in work = { await hub.convert(draft) } }
            }
        case .merge(let items):
            if let draft = PDFMergeDraft(items) {
                PDFMergeView(draft: draft) { draft in work = { await hub.merge(draft) } }
            }
        case .tags(let items): TagPicker(items: items)
        case .info(let item): InformationView(item: item)
        case .share(let files, _): ShareSheet(files: files).presentationDetents([.medium, .large])
        case .newFolder, .newFile, .rename: EmptyView()
        }
    }
}
