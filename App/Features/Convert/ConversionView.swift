import SheetCore
import StorageCore
import SwiftUI

/// Into what files are turned, and how.
struct ConversionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ConversionDraft
    /// Called before the sheet closes.
    private let convert: (ConversionDraft) -> Void

    init(draft: ConversionDraft, convert: @escaping (ConversionDraft) -> Void) {
        _draft = State(initialValue: draft)
        self.convert = convert
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("New format", selection: $draft.target) {
                        ForEach(draft.targets) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("New format")
                } footer: {
                    Text(explanation)
                }
                options
                files
            }
            .navigationTitle("Convert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Convert") {
                        convert(draft)
                        dismiss()
                    }
                    .accessibilityIdentifier("convert.start")
                }
            }
        }
    }

    @ViewBuilder private var options: some View {
        if draft.target.isPicture {
            Section("Size of the pictures") {
                Picker("Size of the pictures", selection: $draft.resolution) {
                    ForEach(ConversionDraft.Resolution.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        if draft.target == .csv {
            Section("Between the values") {
                Picker("Between the values", selection: $draft.separator) {
                    Text("Comma").tag(CSVWriter.Separator.comma)
                    Text("Semicolon").tag(CSVWriter.Separator.semicolon)
                    Text("Tab").tag(CSVWriter.Separator.tab)
                }
                .pickerStyle(.segmented)
            }
        }
        if draft.canBeJoined {
            Section { Toggle("All pictures in one PDF", isOn: $draft.isJoined) }
        }
    }

    private var files: some View {
        Section(draft.items.count == 1 ? "File" : "\(draft.items.count) files") {
            ForEach(draft.items) { item in
                Label { Text(item.name).lineLimit(2).truncationMode(.middle) } icon: { FileIcon(item, width: 24) }
            }
            .onMove { draft.items.move(fromOffsets: $0, toOffset: $1) }
        }
        .environment(\.editMode, .constant(draft.canBeJoined && draft.isJoined ? .active : .inactive))
    }

    private var explanation: String {
        let place = "The result is saved next to the file, which stays as it is."
        return switch draft.target {
        case .csv: "\(place) A CSV file holds the values of one sheet, without colors, formulas and charts."
        case .txt: "\(place) Text files hold no pictures and no formatting."
        case .png: "\(place) PNG is exact, and best for text and drawings."
        case .jpeg: "\(place) JPEG files are smaller, and best for photos."
        case .xlsx where draft.items.contains { ConversionTarget.isOldSheet($0.name) }:
            "\(place) Formulas in old files become their results. Charts, pictures and comments are left out."
        default: place
        }
    }
}
