import SheetCore
import SwiftUI

/// Everything below the cells: the buttons for them or the signs for a formula, and the sheets of the file.
struct SheetLowerBar: View {
    let model: SheetModel
    let keyboard: SheetKeyboard
    @Binding var display: SheetScreen.Display

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            if keyboard.isOpen {
                SheetTypingBar(model: model, keyboard: keyboard)
                // A formula can go on with the cells of another sheet.
                if model.edit?.isFormula == true, model.sheets.count > 1 {
                    Divider()
                    SheetTabs(model: model, display: $display)
                }
            } else {
                if let palette = display.palette {
                    WordColorStrip(palette: palette, chosen: chosen(palette)) { value in
                        let color = value.flatMap { UInt32($0, radix: 16) }.map(SheetColor.rgb)
                        Task { await model.format(palette == .fill ? .fill(color) : .textColor(color)) }
                    }
                    Divider()
                }
                SheetFormatBar(model: model, keyboard: keyboard, display: $display, chosen: chosen)
                Divider()
                SheetTabs(model: model, display: $display)
            }
        }
        .background(.bar)
        .animation(.snappy, value: display.palette)
    }

    private func chosen(_ palette: WordPalette) -> String? {
        let color = palette == .fill ? model.look.fill : model.look.textColor
        guard let color, let number = model.book?.styles.palette.rgb(color) else { return nil }
        let text = String(number, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(6 - text.count, 0)) + text
    }
}

/// The buttons for the chosen cells.
private struct SheetFormatBar: View {
    let model: SheetModel
    let keyboard: SheetKeyboard
    @Binding var display: SheetScreen.Display
    let chosen: (WordPalette) -> String?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                Button("Type", systemImage: "keyboard") {
                    model.beginEditing()
                    keyboard.open()
                }
                .accessibilityIdentifier("sheet.type")
                insertMenu
                text
                WordColorButton(palette: .letters, chosen: chosen(.letters), open: $display.palette)
                WordColorButton(palette: .fill, chosen: chosen(.fill), open: $display.palette)
                lineMenu
                placeMenu
                numberMenu
                SheetListMenu(model: model, display: $display)
                moreMenu
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .labelStyle(.iconOnly)
        .buttonStyle(PDFBarButtonStyle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Format")
    }

    private func run(_ change: LookChange) { Task { await model.format(change) } }

    // MARK: Insert

    private var insertMenu: some View {
        Menu("Insert", systemImage: "plus") {
            Button("Sum", systemImage: "sum") {
                model.insertSum()
                keyboard.open()
            }
            Menu("Chart", systemImage: "chart.bar") {
                ForEach(SheetChart.Kind.allCases, id: \.self) { kind in
                    Button(kind.title, systemImage: kind.symbol) { Task { await model.addChart(kind) } }
                }
            }
            .disabled(!model.canHaveSheets)
            Section {
                Button("Row above") { Task { await model.insert(.rows) } }
                Button("Row below") { Task { await model.insert(.rows, isAfter: true) } }
                Button("Column to the left") { Task { await model.insert(.columns) } }
                Button("Column to the right") { Task { await model.insert(.columns, isAfter: true) } }
            }
        }
        .accessibilityIdentifier("sheet.insert")
    }

    // MARK: Look

    @ViewBuilder private var text: some View {
        let look = model.look
        WordToggle("Bold", "bold", isOn: look.isBold) { run(.bold(!look.isBold)) }
        WordToggle("Italic", "italic", isOn: look.isItalic) { run(.italic(!look.isItalic)) }
        WordToggle("Underline", "underline", isOn: look.underline != nil) {
            run(.underline(look.underline == nil ? .single : nil))
        }
        Menu {
            ForEach([8.0, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 36, 48, 72], id: \.self) { size in
                WordChoiceButton(size.formatted(), isChosen: size == look.fontSize) { run(.fontSize(size)) }
            }
        } label: {
            Text(look.fontSize.formatted(.number.precision(.fractionLength(0...1))))
                .font(.subheadline.weight(.medium)).monospacedDigit().frame(minWidth: 30, minHeight: 44)
        }
        .accessibilityLabel("Size of the letters")
    }

    private var lineMenu: some View {
        Menu("Borders", systemImage: "square.grid.2x2") {
            ForEach(Workbook.LinePlace.allCases, id: \.self) { place in
                Button(place.title, systemImage: place.symbol) { Task { await model.setLines(place) } }
            }
        }
        .accessibilityIdentifier("sheet.borders")
    }

    private var placeMenu: some View {
        Menu("Place of the text", systemImage: symbol(of: model.look.horizontal)) {
            let look = model.look
            Section {
                ForEach([CellLook.Horizontal.general, .left, .center, .right], id: \.self) { side in
                    WordChoiceButton(title(of: side), symbol(of: side), isChosen: look.horizontal == side) {
                        run(.horizontal(side))
                    }
                }
            }
            Section {
                WordChoiceButton("Top", "arrow.up.to.line", isChosen: look.vertical == .top) { run(.vertical(.top)) }
                WordChoiceButton("Middle", "arrow.up.and.down", isChosen: look.vertical == .center) {
                    run(.vertical(.center))
                }
                WordChoiceButton("Bottom", "arrow.down.to.line", isChosen: look.vertical == .bottom) {
                    run(.vertical(.bottom))
                }
            }
            Section {
                WordChoiceButton("Several lines", "text.append", isChosen: look.wraps) { run(.wraps(!look.wraps)) }
                WordChoiceButton("Merge cells", "arrow.triangle.merge", isChosen: model.isMerged) {
                    Task { await model.toggleMerge() }
                }
            }
        }
    }

    private func title(of side: CellLook.Horizontal) -> String {
        switch side {
        case .left: "Left"
        case .center: "Center"
        case .right: "Right"
        default: "Automatic"
        }
    }

    private func symbol(of side: CellLook.Horizontal) -> String {
        switch side {
        case .center, .centerContinuous: "text.aligncenter"
        case .right: "text.alignright"
        case .general: "text.justify"
        default: "text.alignleft"
        }
    }

    // MARK: Numbers

    private var numberMenu: some View {
        Menu("Number", systemImage: "number") {
            formats(SheetNumberFormat.numbers)
            Menu("Currency") { formats(SheetNumberFormat.currencies) }
            Menu("Date and time") { formats(SheetNumberFormat.dates) }
            Section {
                Button("More decimals", systemImage: "plus") { Task { await model.changeDecimals(by: 1) } }
                Button("Fewer decimals", systemImage: "minus") { Task { await model.changeDecimals(by: -1) } }
            }
        }
        .accessibilityIdentifier("sheet.number")
    }

    private func formats(_ formats: [SheetNumberFormat]) -> some View {
        ForEach(formats) { format in
            WordChoiceButton(format.title, isChosen: model.look.format.code == format.code) {
                run(.format(format.code))
            }
        }
    }

    private var moreMenu: some View {
        Menu("More for the cells", systemImage: "ellipsis") {
            WordChoiceButton("Strikethrough", "strikethrough", isChosen: model.look.isStruck) {
                run(.struck(!model.look.isStruck))
            }
            Button("Remove the format", systemImage: "eraser") { Task { await model.clear(.look) } }
            Section {
                Button("Fill down", systemImage: "arrow.down.square") { Task { await model.fill(isDown: true) } }
                Button("Fill to the right", systemImage: "arrow.right.square") {
                    Task { await model.fill(isDown: false) }
                }
            }
            .disabled(model.selection.isOneCell)
            Section {
                Button("Delete rows", systemImage: "trash", role: .destructive) { Task { await model.delete(.rows) } }
                Button("Delete columns", systemImage: "trash", role: .destructive) {
                    Task { await model.delete(.columns) }
                }
            }
        }
    }
}

/// Sorting and filtering.
private struct SheetListMenu: View {
    let model: SheetModel
    @Binding var display: SheetScreen.Display

    var body: some View {
        Menu("Sort and filter", systemImage: "line.3.horizontal.decrease") {
            Button("A to Z, small to large", systemImage: "arrow.down") {
                Task { await model.sort(isDescending: false) }
            }
            Button("Z to A, large to small", systemImage: "arrow.up") {
                Task { await model.sort(isDescending: true) }
            }
            Button("Sort by several columns", systemImage: "arrow.up.arrow.down") {
                Task { if let area = await model.listArea() { display.dialog = .sort(area) } }
            }
            Section {
                Toggle("Filter", systemImage: "line.3.horizontal.decrease.circle", isOn: Binding {
                    model.hasFilter
                } set: { _ in
                    Task { await model.toggleFilter() }
                })
            }
        }
        .accessibilityIdentifier("sheet.list")
    }
}

extension SheetChart.Kind {
    var title: String {
        switch self {
        case .columns: "Columns"
        case .bars: "Bars"
        case .line: "Lines"
        case .pie: "Pie"
        }
    }

    var symbol: String {
        switch self {
        case .columns: "chart.bar"
        case .bars: "chart.bar.xaxis"
        case .line: "chart.xyaxis.line"
        case .pie: "chart.pie"
        }
    }
}

extension Workbook.LinePlace {
    var title: String {
        switch self {
        case .all: "All"
        case .none: "None"
        case .outline: "Around"
        case .top: "Top"
        case .bottom: "Bottom"
        case .left: "Left"
        case .right: "Right"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .none: "square.dashed"
        case .outline: "square"
        case .top: "arrow.up.to.line"
        case .bottom: "arrow.down.to.line"
        case .left: "arrow.left.to.line"
        case .right: "arrow.right.to.line"
        }
    }
}
