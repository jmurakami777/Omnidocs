import SheetCore
import SwiftUI

/// Looks for words in the cells of a sheet, and puts others in their place.
struct SheetSearchBar: View {
    @FocusState private var isFocused: Bool
    @State private var isReplacing = false
    @Bindable var model: SheetModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.quiet).accessibilityHidden(true)
                    field("Find", text: $model.search.query)
                        .focused($isFocused)
                        .submitLabel(.search)
                        .onSubmit { model.moveFound(by: 1) }
                        .accessibilityIdentifier("search")
                    Text(model.search.status).font(.footnote).monospacedDigit().foregroundStyle(Theme.quiet)
                        .accessibilityIdentifier("search-status")
                }
                .modifier(WordFieldLook())
                Group {
                    Button("Previous place", systemImage: "chevron.up") { model.moveFound(by: -1) }
                    Button("Next place", systemImage: "chevron.down") { model.moveFound(by: 1) }
                }
                .disabled(model.search.found.isEmpty)
                options
                Button("Close the search", systemImage: "xmark.circle.fill") {
                    model.endSearch()
                    close()
                }
            }
            if isReplacing { replacement }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(PDFBarButtonStyle())
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .onAppear { isFocused = true }
        .task(id: Wanted(query: model.search.query, options: model.search.options)) {
            // Someone who is still typing does not want results for half a word.
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            await model.find()
        }
    }

    private struct Wanted: Equatable {
        let query: String
        let options: Workbook.SearchOptions
    }

    private var options: some View {
        Menu("Options", systemImage: "slider.horizontal.3") {
            Toggle("Replace", isOn: $isReplacing)
            Toggle("Same capital letters", isOn: $model.search.options.matchesCase)
            Toggle("Whole cells", isOn: $model.search.options.isWholeCell)
            Toggle("Also in formulas", isOn: $model.search.options.searchesFormulas)
        }
    }

    private var replacement: some View {
        HStack(spacing: 4) {
            field("Replace with", text: $model.search.replacement)
                .accessibilityIdentifier("replacement")
                .modifier(WordFieldLook())
            Group {
                Button("Replace") { Task { await model.replaceFound(isAll: false) } }
                Button("All") { Task { await replaceAll() } }.accessibilityLabel("Replace all")
            }
            .labelStyle(.titleOnly)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 4)
            .disabled(model.search.found.isEmpty)
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text).autocorrectionDisabled().textInputAutocapitalization(.never)
    }

    private func replaceAll() async {
        let count = await model.replaceFound(isAll: true)
        model.file.notice = count == 1 ? "One cell was changed." : "\(count) cells were changed."
    }
}
