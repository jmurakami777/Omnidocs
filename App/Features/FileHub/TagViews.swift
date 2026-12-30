import StorageCore
import SwiftUI

/// A tag while the user is editing it. Without `tag` it becomes a new one.
struct TagDraft: Identifiable {
    let id = UUID()
    let tag: Tag?
    var name: String
    var color: TagColor

    init(_ tag: Tag? = nil) {
        self.tag = tag
        name = tag?.name ?? ""
        color = tag?.color ?? .blue
    }

    var isComplete: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }
}

struct TagEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: TagDraft
    let save: (TagDraft) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $draft.name)
                Section("Colour") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 12) {
                        ForEach(TagColor.allCases, id: \.self) { color in circle(color) }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle(draft.tag == nil ? "New tag" : "Edit tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        dismiss()
                        save(draft)
                    }
                    .disabled(!draft.isComplete)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func circle(_ color: TagColor) -> some View {
        let isChosen = draft.color == color
        return Button { draft.color = color } label: {
            Circle()
                .fill(color.color)
                .frame(width: 32, height: 32)
                .padding(6)
                .overlay { Circle().stroke(color.color, lineWidth: isChosen ? 3 : 0) }
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.rawValue.capitalized)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Puts tags on files or takes them off.
struct TagPicker: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    @State private var selection: TagSelection
    @State private var newTag: TagDraft?
    private let items: [FileItem]

    init(items: [FileItem]) {
        self.items = items
        _selection = State(initialValue: TagSelection(items))
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(hub.tags) { tag in row(tag) }
                Button("New tag", systemImage: "plus") { newTag = TagDraft() }
            }
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $newTag) { draft in
                TagEditor(draft: draft) { draft in Task { await create(draft) } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ tag: Tag) -> some View {
        let state = selection.state(of: tag)
        return Button { toggle(tag) } label: {
            HStack(spacing: 12) {
                Circle().fill(tag.color.color).frame(width: 14, height: 14)
                Text(tag.name).foregroundStyle(Color.primary)
                Spacer()
                if state != .none { Image(systemName: state == .all ? "checkmark" : "minus") }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(state == .all ? .isSelected : [])
        .accessibilityValue(state == .some ? "on some of the files" : "")
        .accessibilityIdentifier("tag.\(tag.name)")
    }

    private func toggle(_ tag: Tag) {
        let isOn = selection.toggle(tag)
        Task { await hub.setTag(tag, on: items, isOn: isOn) }
    }

    /// Whoever creates a tag here wants it on these files.
    private func create(_ draft: TagDraft) async {
        guard let tag = await hub.createTag(named: draft.name, color: draft.color) else { return }
        toggle(tag)
    }
}
