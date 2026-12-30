import SheetCore
import SwiftUI

/// The sheets of the file, and the sum of the chosen cells.
struct SheetTabs: View {
    let model: SheetModel
    @Binding var display: SheetScreen.Display

    var body: some View {
        VStack(spacing: 0) {
            if model.summary.count > 1 { SheetSummaryLine(summary: model.summary) }
            HStack(spacing: 0) {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) { ForEach(model.sheets, id: \.id) { sheet in tab(sheet).id(sheet.id) } }
                            .padding(.horizontal, 12)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: model.sheetID, initial: true) { _, id in withAnimation { reader.scrollTo(id) } }
                }
                if model.canHaveSheets { buttons }
            }
            .frame(minHeight: 44)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sheets")
    }

    private func tab(_ sheet: Sheet) -> some View {
        let isShown = sheet.id == model.sheetID
        return Button { Task { await model.show(sheet: sheet.id) } } label: {
            HStack(spacing: 6) {
                if let color = sheet.tabColor.flatMap({ model.book?.styles.palette.rgb($0) }) {
                    Circle().fill(Color(light: color, dark: color)).frame(width: 8, height: 8)
                }
                Text(sheet.name).font(.subheadline.weight(isShown ? .semibold : .regular)).lineLimit(1)
                if sheet.isProtected { Image(systemName: "lock.fill").font(.caption2).accessibilityLabel("Protected") }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(isShown ? Theme.paper : .clear, in: .rect(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).stroke(isShown ? Color.accentColor : .clear, lineWidth: 1.5)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isShown ? Color.accentColor : .primary)
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .accessibilityIdentifier("tab.\(sheet.name)")
        .contextMenu { if model.canHaveSheets { actions(sheet) } }
    }

    @ViewBuilder private func actions(_ sheet: Sheet) -> some View {
        Button("Rename", systemImage: "pencil") { display.name = .sheet(sheet.id, sheet.name) }
        Button("Duplicate", systemImage: "plus.square.on.square") { run { await $0.duplicateSheet(sheet.id) } }
        Button("Move to the left", systemImage: "arrow.left") { run { await $0.moveSheet(sheet.id, by: -1) } }
            .disabled(sheet.id == model.sheets.first?.id)
        Button("Move to the right", systemImage: "arrow.right") { run { await $0.moveSheet(sheet.id, by: 1) } }
            .disabled(sheet.id == model.sheets.last?.id)
        Button("Hide", systemImage: "eye.slash") { run { await $0.setVisible(false, sheet: sheet.id) } }
            .disabled(model.sheets.count < 2)
        // Undo brings it back, so nobody has to confirm this.
        Button("Delete", systemImage: "trash", role: .destructive) { run { await $0.deleteSheet(sheet.id) } }
            .disabled(model.sheets.count < 2)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            if !model.hiddenSheets.isEmpty {
                Menu("Hidden sheets", systemImage: "eye") {
                    ForEach(model.hiddenSheets, id: \.id) { sheet in
                        Button("Show \"\(sheet.name)\"") { run { await $0.setVisible(true, sheet: sheet.id) } }
                    }
                }
            }
            Button("New sheet", systemImage: "plus") { run { await $0.addSheet() } }
                .accessibilityIdentifier("sheet.new")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(PDFBarButtonStyle())
        .padding(.trailing, 8)
    }

    private func run(_ work: @escaping @MainActor (SheetModel) async -> Void) {
        let model = model
        Task { if await model.commit() { await work(model) } }
    }
}

/// What Excel shows in its last line.
private struct SheetSummaryLine: View {
    let summary: SheetSummary

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 16) {
                if summary.numbers > 0 {
                    value("Sum", summary.sum)
                    if let average = summary.average { value("Average", average) }
                }
                Text("Count: \(summary.count)")
                if let smallest = summary.smallest { value("Smallest", smallest) }
                if let largest = summary.largest { value("Largest", largest) }
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Theme.quiet)
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("sheet.summary")
    }

    private func value(_ title: String, _ number: Double) -> some View {
        Text("\(title): \(summary.format.text(.number(number)) ?? number.formatted())")
    }
}
