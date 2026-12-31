import SlideCore
import SwiftUI

/// Everything below the slide: buttons for new things, for the chosen shape or for the text.
struct SlideLowerBar: View {
    let model: SlideModel
    @Binding var display: SlideScreen.Display

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            if let palette = display.palette, hasFormat {
                SlideColorStrip(
                    palette: palette, colors: SlidePalette.colors(of: model), current: palette.current(in: model)
                ) { paint in
                    Task { await use(paint, for: palette) }
                }
                Divider()
            }
            HStack(spacing: 0) {
                buttons
                // Always in sight, also where the other buttons need more room than an iPhone has.
                if model.typing != nil {
                    Button("Done") { Task { await model.endTyping() } }
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 12)
                        .accessibilityIdentifier("slides.done")
                }
            }
            .buttonStyle(PDFBarButtonStyle())
        }
        .background(.bar)
        .animation(.snappy, value: display.palette)
        .onChange(of: model.item) { _, item in if item == nil { display.palette = nil } }
    }

    private var buttons: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                if model.typing != nil {
                    SlideTextButtons(model: model, palette: $display.palette)
                } else if let item = model.chosen {
                    SlideItemButtons(model: model, item: item, display: $display)
                } else {
                    SlideInsertButtons(model: model, display: $display)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .labelStyle(.iconOnly)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Format")
    }

    private var hasFormat: Bool { model.typing != nil || model.chosen != nil }

    private func use(_ paint: SlidePaint, for palette: SlidePalette) async {
        var change = SlideRunChange()
        switch palette {
        case .letters: change.color = paint
        case .marker: change.marker = paint
        case .fill: return await model.fill(paint)
        case .line: return await model.line(paint)
        }
        await model.format(change)
    }
}

/// Nothing is chosen: what can be added.
private struct SlideInsertButtons: View {
    let model: SlideModel
    @Binding var display: SlideScreen.Display

    var body: some View {
        Button("New slide", systemImage: "plus.rectangle") { display.dialog = .layout }
            .accessibilityIdentifier("slides.new")
        Button("Text", systemImage: "textbox") { Task { await model.add(.text) } }
            .accessibilityIdentifier("slides.text")
        Button("Shape", systemImage: "square.on.circle") { display.dialog = .shapes }
            .accessibilityIdentifier("slides.shape")
        Menu("Line", systemImage: "line.diagonal") {
            Button("Line", systemImage: "line.diagonal") { Task { await model.add(.line(isArrow: false)) } }
            Button("Arrow", systemImage: "line.diagonal.arrow") { Task { await model.add(.line(isArrow: true)) } }
        }
        Menu("Picture", systemImage: "photo") {
            Button("Photos", systemImage: "photo.on.rectangle") { display.choosePicture(from: .photos) }
            Button("Files", systemImage: "folder") { display.choosePicture(from: .files) }
        }
        Button("Background", systemImage: "rectangle.inset.filled") { display.dialog = .background }
            .accessibilityIdentifier("slides.background")
        Button("Theme", systemImage: "paintpalette") { display.dialog = .design }
            .accessibilityIdentifier("slides.theme")
    }
}

/// For the chosen shape.
private struct SlideItemButtons: View {
    let model: SlideModel
    let item: SlideItem
    @Binding var display: SlideScreen.Display

    var body: some View {
        if item.takesText {
            Button("Write", systemImage: "keyboard") { Task { await model.beginTyping(.shape(item.id)) } }
                .accessibilityIdentifier("slides.write")
        }
        if item.canBePainted {
            SlideColorButton(
                palette: .fill, current: SlidePalette.fill.current(in: model), open: $display.palette
            )
        }
        if item.canBePainted || item.isConnector {
            SlideColorButton(
                palette: .line, current: SlidePalette.line.current(in: model), open: $display.palette
            )
            Menu("Width of the line", systemImage: "lineweight") {
                ForEach([0.75, 1, 1.5, 2.25, 3, 4.5, 6], id: \.self) { width in
                    WordChoiceButton(width.formatted() + " pt", isChosen: item.line?.width == width) {
                        Task { await model.line(nil, width: width) }
                    }
                }
            }
        }
        if item.takesText { SlideTextButtons(model: model, palette: $display.palette) }
        Menu("Order", systemImage: "square.3.layers.3d") {
            Button("To the front", systemImage: "square.3.layers.3d.top.filled") { run { await model.order(.front) } }
            Button("Forward", systemImage: "arrow.up") { run { await model.order(.forward) } }
            Button("Backward", systemImage: "arrow.down") { run { await model.order(.backward) } }
            Button("To the back", systemImage: "square.3.layers.3d.bottom.filled") {
                run { await model.order(.back) }
            }
        }
        if !item.children.isEmpty {
            Button("Ungroup", systemImage: "rectangle.3.group") { run { await model.ungroup() } }
        }
        if item.content.canBeCopied {
            Button("Duplicate", systemImage: "plus.square.on.square") { run { await model.duplicateItem() } }
                .accessibilityIdentifier("slides.duplicate")
        }
        Button("Description", systemImage: "text.bubble") { display.dialog = .explanation }
        Button("Delete", systemImage: "trash", role: .destructive) { run { await model.deleteItem() } }
            .accessibilityIdentifier("slides.delete")
    }

    private func run(_ work: @escaping @MainActor () async -> Void) { Task { await work() } }
}

extension SlideItem {
    /// Whether it has an area and a line of its own.
    fileprivate var canBePainted: Bool {
        switch content {
        case .shape: !isConnector
        case .picture: true
        default: false
        }
    }
}

/// For letters and paragraphs, while somebody writes or for the whole shape.
struct SlideTextButtons: View {
    let model: SlideModel
    @Binding var palette: SlidePalette?

    private static let sizes = [10.0, 12, 14, 16, 18, 20, 24, 28, 32, 36, 40, 44, 54, 60, 72, 96]
    /// All of them are on every iPhone and in every Office.
    private static let fonts = [
        "Arial", "Calibri", "Cambria", "Courier New", "Georgia", "Times New Roman", "Trebuchet MS", "Verdana",
    ]

    var body: some View {
        let look = model.letters ?? SlideRunLook()
        WordToggle("Bold", "bold", isOn: look.isBold) { format { $0.isBold = !look.isBold } }
        WordToggle("Italic", "italic", isOn: look.isItalic) { format { $0.isItalic = !look.isItalic } }
        WordToggle("Underline", "underline", isOn: look.isUnderlined) {
            format { $0.isUnderlined = !look.isUnderlined }
        }
        WordToggle("Strikethrough", "strikethrough", isOn: look.isStruck) { format { $0.isStruck = !look.isStruck } }
        Menu {
            ForEach(Self.sizes, id: \.self) { size in
                WordChoiceButton(size.formatted(), isChosen: size == look.size) { format { $0.size = size } }
            }
        } label: {
            Text(look.size.formatted(.number.precision(.fractionLength(0...1))))
                .font(.subheadline.weight(.medium)).monospacedDigit().frame(minWidth: 30, minHeight: 44)
        }
        .accessibilityLabel("Size of the letters")
        .accessibilityIdentifier("slides.size")
        Menu("Font", systemImage: "textformat") {
            ForEach(Self.fonts, id: \.self) { font in
                WordChoiceButton(font, isChosen: font == look.font) { format { $0.font = font } }
            }
        }
        SlideColorButton(palette: .letters, current: look.color, open: $palette)
        SlideColorButton(palette: .marker, current: look.marker, open: $palette)
        placeMenu
        listMenu
    }

    private var placeMenu: some View {
        let paragraph = model.paragraph ?? SlideParagraph(), anchor = model.chosen?.text?.anchor
        return Menu("Place of the text", systemImage: paragraph.alignment.symbol) {
            Section {
                ForEach(SlideParagraph.Alignment.allCases, id: \.self) { side in
                    WordChoiceButton(side.title, side.symbol, isChosen: paragraph.alignment == side) {
                        arrange { $0.alignment = side }
                    }
                }
            }
            Section {
                ForEach(SlideText.Anchor.allCases, id: \.self) { side in
                    WordChoiceButton(side.title, side.symbol, isChosen: anchor == side) {
                        Task { await model.setAnchor(side) }
                    }
                }
            }
            Section("Lines") {
                ForEach([0.9, 1, 1.15, 1.5, 2], id: \.self) { space in
                    WordChoiceButton(space.formatted(), isChosen: paragraph.lineSpacing == .share(space)) {
                        arrange { $0.lineSpacing = space }
                    }
                }
            }
        }
        .accessibilityIdentifier("slides.place")
    }

    private var listMenu: some View {
        Menu("List", systemImage: "list.bullet") {
            Button("Points", systemImage: "list.bullet") { arrange { $0.list = .bullets } }
            Button("Numbers", systemImage: "list.number") { arrange { $0.list = .numbers } }
            Button("No list", systemImage: "text.alignleft") { arrange { $0.list = SlideParagraphChange.List.none } }
            Section {
                Button("Farther in", systemImage: "increase.indent") { arrange { $0.levels = 1 } }
                Button("Farther out", systemImage: "decrease.indent") { arrange { $0.levels = -1 } }
            }
        }
        .accessibilityIdentifier("slides.list")
    }

    private func format(_ edit: (inout SlideRunChange) -> Void) {
        var change = SlideRunChange()
        edit(&change)
        let new = change
        Task { await model.format(new) }
    }

    private func arrange(_ edit: (inout SlideParagraphChange) -> Void) {
        var change = SlideParagraphChange()
        edit(&change)
        let new = change
        Task { await model.format(new) }
    }
}

extension SlideParagraph.Alignment {
    fileprivate var title: String {
        switch self {
        case .left: "Left"
        case .center: "Center"
        case .right: "Right"
        case .justified: "Justified"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .left: "text.alignleft"
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        case .justified: "text.justify"
        }
    }
}

extension SlideText.Anchor {
    fileprivate var title: String {
        switch self {
        case .top: "Top"
        case .middle: "Middle"
        case .bottom: "Bottom"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .top: "arrow.up.to.line"
        case .middle: "arrow.up.and.down"
        case .bottom: "arrow.down.to.line"
        }
    }
}
