import SwiftUI

/// Asks which pages go into which new file.
struct PDFSplitView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PDFSplitDraft
    private let split: ([ClosedRange<Int>]) -> Void

    init(draft: PDFSplitDraft, split: @escaping ([ClosedRange<Int>]) -> Void) {
        _draft = State(initialValue: draft)
        self.split = split
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Split", selection: $draft.way) {
                    ForEach(PDFSplitDraft.Way.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Section {
                    switch draft.way {
                    case .parts:
                        TextField("1-3, 5, 8-", text: $draft.typed)
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Pages")
                            .accessibilityIdentifier("page numbers")
                    case .equally:
                        LabeledContent("Pages in each file") {
                            TextField("Pages in each file", value: $draft.size, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } footer: {
                    Text(draft.problem ?? draft.summary)
                }
            }
            .navigationTitle("Split")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Split") {
                        split(draft.parts)
                        dismiss()
                    }
                    .disabled(draft.problem != nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
