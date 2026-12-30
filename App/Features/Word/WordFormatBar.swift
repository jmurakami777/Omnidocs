import SwiftUI
import WordCore

/// The buttons for the selected text, right above the keyboard.
struct WordFormatBar: View {
    @State private var hasKeyboard = false
    @State private var palette: WordPalette?
    let model: WordModel
    @Binding var display: WordScreen.Display
    let hideKeyboard: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            if let palette {
                WordColorStrip(palette: palette, chosen: chosen(palette)) { value in
                    run(palette == .text ? .color(value) : .highlight(value))
                }
                Divider()
            }
            buttons
        }
        .buttonStyle(PDFBarButtonStyle())
        .background(.bar)
        .animation(.snappy, value: palette)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            hasKeyboard = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            hasKeyboard = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Format")
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    WordPlaceMenus(model: model, display: $display)
                    insertMenu
                    styleMenu
                    text
                    WordListButtons(model: model)
                    WordParagraphMenu(model: model)
                    more
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            if hasKeyboard {
                Divider().frame(height: 28)
                Button("Hide the keyboard", systemImage: "keyboard.chevron.compact.down", action: hideKeyboard)
                    .padding(.horizontal, 6)
            }
        }
        .labelStyle(.iconOnly)
    }

    private func chosen(_ palette: WordPalette) -> String? {
        palette == .text ? model.selection.color : model.selection.highlight
    }

    private func run(_ command: WordCommand) {
        Task { await model.run(command) }
    }

    // MARK: Insert

    private var insertMenu: some View {
        Menu("Insert", systemImage: "plus") {
            Button("Table", systemImage: "tablecells") { display.sheet = .table }
            Menu("Picture", systemImage: "photo") {
                Button("From your photos", systemImage: "photo.on.rectangle") { display.pictureSource = .photos }
                Button("From a file", systemImage: "folder") { display.pictureSource = .files }
            }
            Button("Link", systemImage: "link") {
                display.sheet = .link(address: model.selection.link ?? "", asksForText: !model.selection.isRange)
            }
            if model.story == .body {
                Button("Comment", systemImage: "text.bubble") { display.sheet = .comment(nil) }
                Button("New page", systemImage: "arrow.down.to.line") { run(.newPage) }
            }
            Button("Page number", systemImage: "number.square") { run(.pageNumber) }
        }
        .accessibilityIdentifier("format.insert")
    }

    // MARK: Text

    private var styleMenu: some View {
        Menu {
            ForEach(model.word?.paragraphStyles ?? []) { style in
                WordChoiceButton(style.name, isChosen: style.id == model.selection.style) { run(.style(style.id)) }
            }
        } label: {
            Text(styleName).font(.subheadline.weight(.medium)).lineLimit(1).frame(minHeight: 44)
        }
        .padding(.horizontal, 8)
        .accessibilityLabel("Style: \(styleName)")
        .accessibilityIdentifier("style")
    }

    private var styleName: String {
        model.word?.paragraphStyles.first { $0.id == model.selection.style }?.name ?? "Style"
    }

    @ViewBuilder private var text: some View {
        let selection = model.selection
        WordToggle("Bold", "bold", isOn: selection.isBold) { run(.toggle(.bold)) }
        WordToggle("Italic", "italic", isOn: selection.isItalic) { run(.toggle(.italic)) }
        WordToggle("Underline", "underline", isOn: selection.isUnderlined) { run(.toggle(.underline)) }
        WordSizeMenu(size: selection.size) { run(.size($0)) }
        WordColorButton(palette: .text, chosen: chosen(.text), open: $palette)
        WordColorButton(palette: .marker, chosen: chosen(.marker), open: $palette)
    }

    /// What is needed less often.
    private var more: some View {
        Menu("More for the text", systemImage: "textformat") {
            WordFontMenu(fonts: model.word?.fonts ?? [], chosen: model.selection.font) { run(.font($0)) }
            Section {
                WordChoiceButton("Strikethrough", "strikethrough", isChosen: model.selection.isStruck) {
                    run(.toggle(.strike))
                }
                WordChoiceButton(
                    "Superscript", "textformat.superscript", isChosen: model.selection.position == "superscript"
                ) {
                    run(.toggle(.superscript))
                }
                WordChoiceButton(
                    "Subscript", "textformat.subscript", isChosen: model.selection.position == "subscript"
                ) {
                    run(.toggle(.subscript))
                }
            }
            Button("Remove the format", systemImage: "eraser") { run(.clear) }
        }
    }
}

// MARK: Buttons

/// A button that shows whether the text has something.
struct WordToggle: View {
    let title, symbol: String
    let isOn: Bool
    let action: () -> Void

    init(_ title: String, _ symbol: String, isOn: Bool, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(title, systemImage: symbol, action: action)
            .background(isOn ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
            .accessibilityAddTraits(isOn ? .isSelected : [])
            // iOS can have buttons with the same names above its keyboard.
            .accessibilityIdentifier("format." + title.lowercased())
    }
}

/// A line of a menu with a check mark when it is the current value.
struct WordChoiceButton: View {
    let title: String
    let symbol: String?
    let isChosen: Bool
    let action: () -> Void

    init(_ title: String, _ symbol: String? = nil, isChosen: Bool, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isChosen = isChosen
        self.action = action
    }

    var body: some View {
        Toggle(isOn: Binding { isChosen } set: { _ in action() }) {
            if let symbol { Label(title, systemImage: symbol) } else { Text(title) }
        }
    }
}

/// The sizes that Word offers.
private struct WordSizeMenu: View {
    private static let sizes = [8.0, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 36, 48, 72]

    let size: Double?
    /// Nil: as the style wants it.
    let choose: (Double?) -> Void

    var body: some View {
        Menu {
            ForEach(Self.sizes, id: \.self) { value in
                WordChoiceButton(value.formatted(), isChosen: value == size) { choose(value) }
            }
            Button("As in the style") { choose(nil) }
        } label: {
            Text(size?.formatted(.number.precision(.fractionLength(0...1))) ?? "–")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(minWidth: 30, minHeight: 44)
        }
        .accessibilityLabel("Size of the letters")
        .accessibilityValue(size?.formatted() ?? "different")
    }
}

private struct WordFontMenu: View {
    let fonts: [String]
    let chosen: String?
    /// Nil: as the style wants it.
    let choose: (String?) -> Void

    var body: some View {
        Menu("Font", systemImage: "textformat.alt") {
            ForEach(fonts, id: \.self) { font in
                WordChoiceButton(font, isChosen: font == chosen) { choose(font) }
            }
            Button("As in the style") { choose(nil) }
        }
    }
}
