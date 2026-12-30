import FormulaCore
import SheetCore
import SwiftUI

/// The name of the cell and its text.
struct SheetFormulaBar: View {
    let model: SheetModel
    let keyboard: SheetKeyboard
    let goTo: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Button(action: goTo) {
                    Text(model.edit?.cell.name ?? model.selection.title)
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: 76)
                        .frame(minHeight: 44)
                }
                .accessibilityLabel("Cell \(model.selection.title)")
                .accessibilityHint("Goes to another cell")
                .accessibilityIdentifier("sheet.place")
                Divider().frame(height: 44)
                SheetTextField(
                    model: model, keyboard: keyboard, text: model.typed, edit: model.edit, mentions: mentions,
                    sheet: model.sheetID
                )
                if model.edit != nil { buttons }
            }
            .buttonStyle(.plain)
            Divider()
        }
        .background(Theme.paper)
    }

    private var mentions: [SheetMention] {
        guard let edit = model.edit, let sheet = model.shown?.sheet else { return [] }
        return edit.mentions(on: sheet)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            Button("Cancel", systemImage: "xmark") {
                Task {
                    await model.cancelEditing()
                    keyboard.close()
                }
            }
            .foregroundStyle(Theme.quiet)
            .accessibilityIdentifier("formula.cancel")
            Button("Done", systemImage: "checkmark") {
                Task { if await model.commit() { keyboard.close() } }
            }
            .foregroundStyle(Color.accentColor)
            .accessibilityIdentifier("formula.done")
        }
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .buttonStyle(PDFBarButtonStyle())
    }
}

/// Signs and functions for a formula, right above the keyboard.
struct SheetTypingBar: View {
    private static let signs = ["+", "-", "*", "/", "(", ")", ":", ",", "\"", "&", "=", "<", ">", "%", "$"]
    let model: SheetModel
    let keyboard: SheetKeyboard

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    if model.edit?.isFormula == true { formula } else { steps }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            Divider().frame(height: 28)
            Button("Hide the keyboard", systemImage: "keyboard.chevron.compact.down") {
                Task { if await model.commit() { keyboard.close() } }
            }
            .labelStyle(.iconOnly)
            .padding(.horizontal, 6)
        }
        .frame(minHeight: 48)
        .buttonStyle(PDFBarButtonStyle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Typing")
    }

    @ViewBuilder private var formula: some View {
        ForEach(model.suggestions, id: \.self) { function in
            Button(function) { model.edit?.complete(function) }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 8)
                .accessibilityIdentifier("function.\(function)")
        }
        if model.suggestions.isEmpty {
            ForEach(Self.signs, id: \.self) { sign in
                Button(sign) { model.edit?.insert(sign) }
                    .font(.title3.monospaced())
                    .accessibilityIdentifier("sign.\(sign)")
            }
        }
    }

    @ViewBuilder private var steps: some View {
        Button("Formula", systemImage: "function") {
            if model.edit == nil { model.beginEditing(with: "=") } else { model.edit?.insert("=") }
        }
        .disabled(model.edit?.text.isEmpty == false)
        Button("Sum", systemImage: "sum") { model.insertSum() }.disabled(model.edit != nil)
        Group {
            Button("To the left", systemImage: "arrow.left") { model.startCommit(.left) }
            Button("To the right", systemImage: "arrow.right") { model.startCommit(.right) }
            Button("Up", systemImage: "arrow.up") { model.startCommit(.up) }
            Button("Down", systemImage: "arrow.down") { model.startCommit(.down) }
        }
        .labelStyle(.iconOnly)
    }
}
