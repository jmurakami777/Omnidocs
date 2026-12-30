import FormulaCore
import SheetCore
import StorageCore
import SwiftUI

/// Everything that opens over the cells.
enum SheetDialog: Identifiable {
    case sort(CellRange)
    case filter(SheetFilter, column: Int)
    case chart(Int)
    /// The file exists only as long as the copy is held here.
    case share(TemporaryCopy)

    var id: String {
        switch self {
        case .sort: "sort"
        case .filter(_, let column): "filter \(column)"
        case .chart(let id): "chart \(id)"
        case .share: "share"
        }
    }
}

/// A question for one name.
enum SheetNameQuestion: Equatable {
    /// Of a cell to go to.
    case place
    case sheet(Int, String)
}

extension View {
    func sheetDialogs(_ model: SheetModel, _ display: Binding<SheetScreen.Display>) -> some View {
        modifier(SheetDialogs(model: model, display: display))
    }
}

private struct SheetDialogs: ViewModifier {
    @State private var name = ""
    let model: SheetModel
    @Binding var display: SheetScreen.Display

    func body(content: Content) -> some View {
        content
            .sheet(item: $display.dialog) { dialog in view(for: dialog) }
            .onChange(of: display.name) { _, question in
                if case .sheet(_, let old) = question { name = old } else { name = "" }
            }
            .alert(isPlace ? "Go to a cell" : "Rename the sheet", isPresented: isAsking, presenting: display.name) {
                question in
                TextField(isPlace ? "Such as B200" : "Name", text: $name)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(isPlace ? .characters : .sentences)
                Button(isPlace ? "Go" : "Save") { answer(question) }
                Button("Cancel", role: .cancel) {}
            }
    }

    private var isPlace: Bool { display.name == .place }

    private var isAsking: Binding<Bool> {
        Binding { display.name != nil } set: { if !$0 { display.name = nil } }
    }

    private func answer(_ question: SheetNameQuestion) {
        let name = name
        Task {
            switch question {
            case .place: if !name.isEmpty { await model.go(to: name) }
            case .sheet(let id, let old): if name != old { await model.rename(id, to: name) }
            }
        }
    }

    @ViewBuilder private func view(for dialog: SheetDialog) -> some View {
        switch dialog {
        case .sort(let range): SheetSortView(model: model, range: range)
        case .filter(let filter, let column): SheetFilterView(model: model, filter: filter, column: column)
        case .chart(let id): SheetChartEditor(model: model, id: id)
        case .share(let copy): ShareSheet(files: copy.items).presentationDetents([.medium, .large])
        }
    }
}

/// The frame of a small window with "Cancel" and one more button.
struct SheetWindow<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title, button: String
    let finish: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(button) {
                            finish()
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: Sort

private struct SheetSortView: View {
    private static let mostKeys = 3
    @State private var keys: [Workbook.SortKey] = []
    @State private var hasTitles = false
    let model: SheetModel
    let range: CellRange

    var body: some View {
        SheetWindow(title: "Sort", button: "Sort") {
            let keys = keys, hasTitles = hasTitles
            Task { await model.sort(range, by: keys, hasTitles: hasTitles) }
        } content: {
            Form {
                Section { Toggle("The first row has titles", isOn: $hasTitles) }
                ForEach(keys.indices, id: \.self) { place in
                    Section(place == 0 ? "By" : "Then by") {
                        Picker("Column", selection: key(place).column) {
                            ForEach(columns, id: \.self) { Text(title(of: $0)).tag($0) }
                        }
                        Picker("Order", selection: key(place).isDescending) {
                            Text("A to Z, small to large").tag(false)
                            Text("Z to A, large to small").tag(true)
                        }
                    }
                }
                Section {
                    if keys.count < min(Self.mostKeys, columns.count) {
                        Button("Add another column", systemImage: "plus") { add() }
                    }
                    if keys.count > 1 {
                        Button("Remove the last column", systemImage: "minus") { keys.removeLast() }
                    }
                }
            }
        }
        .onAppear {
            guard keys.isEmpty else { return }
            hasTitles = model.book?.hasTitles(range, of: model.sheetID) ?? false
            let active = model.selection.active.column
            keys = [Workbook.SortKey(column: range.columns.contains(active) ? active : range.columns.lowerBound)]
        }
    }

    /// SwiftUI can still ask for a line that was just removed.
    private func key(_ place: Int) -> Binding<Workbook.SortKey> {
        Binding { keys[safe: place] ?? Workbook.SortKey(column: range.columns.lowerBound) } set: { new in
            if keys.indices.contains(place) { keys[place] = new }
        }
    }

    /// More than this would make the list endless.
    private var columns: [Int] { Array(range.columns.prefix(200)) }

    private func title(of column: Int) -> String {
        let name = "Column " + CellPosition.columnName(column)
        guard hasTitles, let shown = model.shown,
            let cell = shown.sheet.grid[CellPosition(row: range.rows.lowerBound, column: column)] else { return name }
        let text = shown.book.shown(cell)
        return text.isEmpty ? name : text
    }

    private func add() {
        if let next = columns.first(where: { column in !keys.contains { $0.column == column } }) {
            keys.append(Workbook.SortKey(column: next))
        }
    }
}

// MARK: Filter

private struct SheetFilterView: View {
    /// What the lists begin with.
    private struct Texts {
        var all: [String] = []
        var hasBlanks = false
    }

    private enum Kind: String, CaseIterable { case texts = "From a list", test = "By a rule" }

    /// Everything that the user can change here.
    private struct Choice: Equatable {
        let kind: Kind
        let chosen: Set<String>
        let hasBlanks: Bool
        let sign: SheetFilter.Condition.Sign
        let value: String
    }

    @Environment(\.dismiss) private var dismiss
    @State private var texts: Texts?
    @State private var chosen: Set<String> = []
    @State private var hasBlanks = true
    @State private var kind = Kind.texts
    @State private var test = SheetFilter.Condition.Test(.equal, "")
    @State private var words = ""
    /// What it was when the window opened.
    @State private var old: Choice?
    let model: SheetModel
    let filter: SheetFilter
    let column: Int

    var body: some View {
        SheetWindow(title: "Filter", button: "Apply", finish: apply) {
            List {
                Section {
                    Picker("Kind", selection: $kind) {
                        ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if filter.conditions[column] != nil {
                        Button("Show all rows", systemImage: "xmark.circle") {
                            set(nil)
                            dismiss()
                        }
                    }
                }
                if kind == .texts { list } else { rule }
            }
        }
        .task { await begin() }
    }

    // MARK: List

    @ViewBuilder private var list: some View {
        Section {
            TextField("Find in the list", text: $words).autocorrectionDisabled()
            line(words.isEmpty ? "All" : "All that were found", isOn: isAll) { chooseAll(!isAll) }
        }
        Section {
            // Thousands of lines would need long to appear, and nobody reads them.
            ForEach(shownTexts.prefix(1_000), id: \.self) { text in
                line(text, isOn: chosen.contains(text)) { toggle(text) }
            }
            if texts?.hasBlanks == true, words.isEmpty {
                line("Empty cells", isOn: hasBlanks) { hasBlanks.toggle() }
            }
            if texts == nil { ProgressView() }
        } footer: {
            if shownTexts.count > 1_000 { Text("Only the first 1,000 are listed. Find the others by their letters.") }
        }
    }

    private func line(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary).lineLimit(2)
                Spacer()
                if isOn { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var shownTexts: [String] {
        let all = texts?.all ?? []
        return words.isEmpty ? all : all.filter { $0.localizedStandardContains(words) }
    }

    private var isAll: Bool { shownTexts.allSatisfy { chosen.contains($0) } }

    private func chooseAll(_ isOn: Bool) {
        if isOn { chosen.formUnion(shownTexts) } else { chosen.subtract(shownTexts) }
        if words.isEmpty { hasBlanks = isOn }
    }

    private func toggle(_ text: String) {
        if chosen.contains(text) { chosen.remove(text) } else { chosen.insert(text) }
    }

    // MARK: Rule

    private var rule: some View {
        Section {
            Picker("Cells that are", selection: $test.sign) {
                ForEach(SheetFilter.Condition.Sign.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            TextField("Value", text: $test.value).autocorrectionDisabled().accessibilityIdentifier("filter value")
        } footer: {
            Text("In a text, * stands for any letters: \"A*\" finds everything that begins with A.")
        }
    }

    // MARK: Beginning and ending

    private func begin() async {
        guard let shown = model.shown else { return }
        let (all, hasBlanks) = await Self.texts(shown, filter, column)
        texts = Texts(all: all, hasBlanks: hasBlanks)
        switch filter.conditions[column] {
        case .texts(let texts, let blanks):
            // Excel does not look at capital letters here.
            let old = Set(texts.map { $0.lowercased() })
            (chosen, self.hasBlanks) = (Set(all.filter { old.contains($0.lowercased()) }), blanks)
        case .tests(let tests, _):
            chosen = Set(all)
            (kind, test) = (.test, tests.first ?? test)
        case .other, nil: chosen = Set(all)
        }
        old = choice
    }

    private var choice: Choice {
        Choice(kind: kind, chosen: chosen, hasBlanks: hasBlanks, sign: test.sign, value: test.value)
    }

    private nonisolated static func texts(
        _ shown: ShownSheet, _ filter: SheetFilter, _ column: Int
    ) async -> ([String], Bool) {
        let found = shown.book.filterTexts(column: column, of: filter, in: shown.sheet.id)
        return (found.texts, found.hasBlanks)
    }

    private func apply() {
        // The file can have a filter that this window cannot show completely. It stays unless somebody changes it.
        guard let texts, let old, choice != old else { return }
        if kind == .test { return set(test.value.isEmpty ? nil : .tests([test], needsAll: true)) }
        let isEverything = chosen.count == texts.all.count && (hasBlanks || !texts.hasBlanks)
        set(isEverything ? nil : .texts(chosen, blanks: hasBlanks && texts.hasBlanks))
    }

    private func set(_ condition: SheetFilter.Condition?) {
        Task { await model.setFilter(condition, column: column, of: filter) }
    }
}

extension SheetFilter.Condition.Sign {
    fileprivate var title: String {
        switch self {
        case .equal: "equal to"
        case .notEqual: "not equal to"
        case .greaterThan: "greater than"
        case .greaterThanOrEqual: "greater than or equal to"
        case .lessThan: "less than"
        case .lessThanOrEqual: "less than or equal to"
        }
    }
}
