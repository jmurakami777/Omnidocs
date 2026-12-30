import PDFCore
import SwiftUI

/// Under the pages while the user marks what has to go: how much it is so far, and the button that removes it.
struct PDFBlackOutBar: View {
    let editor: PDFEditor
    let confirm: () -> Void

    var body: some View {
        let count = editor.coverCount
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(count == 0 ? "Nothing is marked yet" : "\(count) area\(count == 1 ? " is" : "s are") marked")
                    .font(.subheadline.weight(.semibold))
                Text(PDFTool.blackOut.hint).font(.footnote).foregroundStyle(Theme.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Black out", action: confirm).buttonStyle(.borderedProminent).disabled(count == 0)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

/// The last question before something is gone for good.
struct PDFBlackOutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var removesDetails = true
    let editor: PDFEditor
    /// Called before the sheet closes.
    let start: (_ isInCopy: Bool, _ removesDetails: Bool) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(
                        """
                        Everything under the black areas is removed from the file. Pages with such areas become \
                        pictures. The other words on them can still be found and copied.
                        """
                    )
                }
                Section {
                    Toggle("Remove title, author and other details", isOn: $removesDetails)
                } footer: {
                    if editor.contents.attachmentCount > 0 {
                        Text("Other files are attached to this PDF. OmniDocs does not look into them.")
                    }
                }
                Section {
                    Button("Black out in a copy", systemImage: "doc.on.doc") { finish(isInCopy: true) }
                    Button("Black out in this file", systemImage: "eye.slash", role: .destructive) {
                        finish(isInCopy: false)
                    }
                } footer: {
                    Text("In a copy, the file with all its words stays as it is.")
                }
            }
            .navigationTitle("Black out")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func finish(isInCopy: Bool) {
        start(isInCopy, removesDetails)
        dismiss()
    }
}

/// Removed words that still stand somewhere else in the file.
struct PDFLeftoverSheet: View {
    @Environment(\.dismiss) private var dismiss
    let leftovers: [PDFLeftover]
    let info: PDFInfo
    let go: (Int) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(leftovers, id: \.word) { leftover in
                        Button {
                            if let page = leftover.pages.first { go(page) }
                            dismiss()
                        } label: {
                            Text(leftover.text(pageTitle: info.title)).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .foregroundStyle(.primary)
                        .disabled(leftover.pages.isEmpty)
                    }
                } header: {
                    Text("The marked areas are black now. These words still stand somewhere else in the file:")
                        .textCase(nil)
                } footer: {
                    Text("Touch a line to see the page. Then you can black out these places, too.")
                }
            }
            .navigationTitle("Check these places")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
