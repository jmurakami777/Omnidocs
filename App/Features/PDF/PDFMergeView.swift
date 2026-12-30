import StorageCore
import SwiftUI

/// Name and order of the PDF files that are going to be one.
struct PDFMergeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PDFMergeDraft
    /// Called before the sheet closes.
    private let merge: (PDFMergeDraft) -> Void

    init(draft: PDFMergeDraft, merge: @escaping (PDFMergeDraft) -> Void) {
        _draft = State(initialValue: draft)
        self.merge = merge
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Name") {
                    TextField("Name", text: $draft.name).accessibilityIdentifier("name")
                }
                Section {
                    ForEach(draft.items) { item in
                        Label(item.name, systemImage: "doc.text").lineLimit(2).truncationMode(.middle)
                    }
                    .onMove { draft.items.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text("Order")
                } footer: {
                    Text(
                        draft.problem ?? """
                            The new file is saved next to the first one and gets its password. The files stay as they \
                            are. Bookmarks and form fields are taken over.
                            """
                    )
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Merge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge") {
                        merge(draft)
                        dismiss()
                    }
                    .disabled(draft.problem != nil)
                }
            }
        }
    }
}
