import StorageCore
import SwiftUI

struct TrashScreen: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var model: TrashModel
    /// The user has to confirm these, because they cannot be brought back.
    @State private var condemned: [TrashedItem] = []

    init(services: AppServices, hub: HubModel) {
        _model = State(initialValue: TrashModel(library: services.library, report: hub.report))
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.desk)
            .navigationTitle("Recently deleted")
            .toolbar {
                if !model.items.isEmpty {
                    Button("Empty", role: .destructive) { condemned = model.items }
                }
            }
            .confirmationDialog(question, isPresented: isAsking, titleVisibility: .visible) {
                Button("Delete forever", role: .destructive) {
                    let items = condemned
                    Task { await model.deleteForever(items) }
                }
            } message: {
                Text("This cannot be undone.")
            }
            .task { await model.follow() }
    }

    @ViewBuilder private var content: some View {
        if !model.isLoaded {
            ProgressView()
        } else if model.items.isEmpty {
            ContentUnavailableView(
                "Nothing here", systemImage: "trash",
                description: Text("Files you delete stay here until you remove them for good.")
            )
        } else {
            List {
                Section {
                    ForEach(model.items) { item in row(item) }
                } footer: {
                    let size = model.totalSize.formatted(.byteCount(style: .file))
                    Text("Files stay here until you delete them. They use \(size).")
                }
                .listRowBackground(Theme.paper)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    private func row(_ item: TrashedItem) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            FileIcon(kind: item.kind, label: item.typeName, width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).lineLimit(2).truncationMode(.middle)
                Text("Deleted \(item.deleted.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(Theme.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Restore") { Task { await model.restore([item]) } }
                .buttonStyle(.bordered)
                .accessibilityLabel("Restore \(item.name)")
        }
        .padding(.vertical, 5)
        .swipeActions(edge: .trailing) {
            // Without the destructive role the line stays until the user has confirmed.
            Button("Delete", systemImage: "trash") { condemned = [item] }.tint(.red)
        }
        .contextMenu {
            Button("Restore", systemImage: "arrow.uturn.backward") { Task { await model.restore([item]) } }
            Button("Delete forever", systemImage: "trash", role: .destructive) { condemned = [item] }
        }
    }

    private var question: String {
        condemned.count == 1 ? "Delete \"\(condemned[0].name)\" forever?" : "Delete \(condemned.count) items forever?"
    }

    private var isAsking: Binding<Bool> {
        Binding { !condemned.isEmpty } set: { if !$0 { condemned = [] } }
    }
}

private extension TrashedItem {
    var kind: FileKind { isFolder ? .folder : FileKind(fileExtension: FileName.split(name).fileExtension) }
    var typeName: String { isFolder ? "" : FileName.split(name).fileExtension.uppercased() }
}
