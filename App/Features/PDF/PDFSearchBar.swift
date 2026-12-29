import SwiftUI

/// The search field, and the way from one place to the next.
struct PDFSearchBar: View {
    @FocusState private var isFocused: Bool
    @Bindable var search: PDFSearch
    @Binding var showsList: Bool
    let close: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.quiet).accessibilityHidden(true)
                TextField("Search in this file", text: $search.text)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { search.move(by: 1) }
                    .accessibilityIdentifier("search")
                Text(status).font(.footnote).monospacedDigit().foregroundStyle(Theme.quiet)
                    .accessibilityIdentifier("search-status")
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(Theme.paper, in: .capsule)
            .overlay { Capsule().stroke(Theme.paperEdge, lineWidth: 1) }
            Group {
                Button("Previous place", systemImage: "chevron.up") { search.move(by: -1) }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Next place", systemImage: "chevron.down") { search.move(by: 1) }
                    .keyboardShortcut("g")
                Button("All places", systemImage: "list.bullet") {
                    isFocused = false
                    showsList.toggle()
                }
            }
            .disabled(search.hits.isEmpty)
            Button("Close the search", systemImage: "xmark.circle.fill") {
                search.text = ""
                close()
            }
            .keyboardShortcut(.cancelAction)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(PDFBarButtonStyle())
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .onAppear { isFocused = true }
    }

    private var status: String {
        if let position = search.position {
            return "\(position + 1) of \(search.hits.count)\(search.hasMore ? "+" : "")"
        }
        return search.hasFoundNothing ? "Not found" : ""
    }
}

/// Large enough for a finger, whatever the symbol.
struct PDFBarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? Color.accentColor : Theme.quiet.opacity(0.5))
            .frame(minWidth: 40, minHeight: 44)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}
