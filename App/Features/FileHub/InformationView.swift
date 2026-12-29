import StorageCore
import SwiftUI

struct InformationView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    let item: FileItem

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        FileThumbnail(item: item, size: CGSize(width: 150, height: 170))
                        Text(item.name)
                            .font(.system(.title3, design: .serif, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                Section {
                    LabeledContent("Kind", value: item.isFolder ? "Folder" : item.typeName)
                    if !item.isFolder { LabeledContent("Size", value: item.sizeText) }
                    if let modified = item.modified {
                        LabeledContent("Changed") { Text(modified, format: .dateTime) }
                    }
                    if let created = item.created {
                        LabeledContent("Created") { Text(created, format: .dateTime) }
                    }
                    LabeledContent("Where", value: place)
                    if !item.tags.isEmpty {
                        LabeledContent("Tags", value: item.tags.map(\.name).joined(separator: ", "))
                    }
                }
            }
            .navigationTitle("Information")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var place: String {
        let root = hub.title(of: .folder(FilePath(item.path.place)))
        let folders = item.path.parent?.components ?? []
        return ([root] + folders).joined(separator: " / ")
    }
}
