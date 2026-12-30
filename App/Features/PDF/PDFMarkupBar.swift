import PDFCore
import SwiftUI

/// The tools, and above them what can be chosen for the one in use or for the selected mark.
struct PDFMarkupBar: View {
    private static let tools = PDFTool.allCases.filter { $0 != .blackOut }

    @State private var showsHint = false
    let editor: PDFEditor
    let chooseSignature: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if showsHint, editor.selection == nil, let tool = editor.tool {
                Text(tool.hint)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: .capsule)
                    .padding(.bottom, 8)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                PDFMarkOptions(editor: editor, chooseSignature: chooseSignature)
                Divider()
                tools
            }
            .background(.bar)
        }
        .animation(.snappy, value: showsHint)
        .task(id: editor.tool) {
            showsHint = true
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { showsHint = false }
        }
    }

    private var tools: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(Self.tools) { tool in button(tool).id(tool) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.leading)
            .onChange(of: editor.tool, initial: true) { _, tool in
                if let tool { scroll.scrollTo(tool) }
            }
        }
    }

    private func button(_ tool: PDFTool) -> some View {
        let isChosen = editor.tool == tool
        return Button(tool.title, systemImage: tool.symbol) {
            editor.tool = tool
            if tool == .signature, editor.signature == nil { chooseSignature() }
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .foregroundStyle(isChosen ? Color.white : Color.accentColor)
        .frame(width: 46, height: 44)
        .background(isChosen ? Color.accentColor : .clear, in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .buttonStyle(.plain)
        .accessibilityHint(tool.hint)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Colour, size and words of the selected mark, or of the next one.
private struct PDFMarkOptions: View {
    private static let textSizes = [8.0, 10, 12, 14, 18, 24, 36, 48], lineWidths = [0.5, 1, 2, 3, 5, 8, 12]

    @State private var isAskingForStamp = false
    @State private var stamp = ""
    let editor: PDFEditor
    let chooseSignature: () -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                if hasColor {
                    ForEach(PDFColor.all, id: \.self) { colour($0) }
                }
                if let sizes { sizeMenu(sizes) }
                if let selection = editor.selection {
                    buttons(for: selection)
                } else {
                    switch editor.tool {
                    case .stamp: stampMenu
                    case .signature: Button("Choose a signature", action: chooseSignature)
                    case .select, .eraser: Text(editor.tool?.hint ?? "").font(.footnote).foregroundStyle(Theme.quiet)
                    default: EmptyView()
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46)
        }
        .scrollIndicators(.hidden)
        .buttonStyle(PDFBarButtonStyle())
        .alert("Words of the stamp", isPresented: $isAskingForStamp) {
            TextField("Stamp", text: $stamp)
            Button("Cancel", role: .cancel) {}
            Button("Use") {
                let words = stamp.trimmingCharacters(in: .whitespacesAndNewlines)
                if !words.isEmpty { editor.stamp = words }
            }
        }
    }

    // MARK: Colour

    private var hasColor: Bool { editor.selection?.hasColor ?? (editor.tool?.hasStyle == true) }

    private func colour(_ color: PDFColor) -> some View {
        let isChosen = editor.style.color.with(opacity: 1) == color
        return Button { editor.setColor(color) } label: {
            Circle()
                .fill(Color(color))
                .frame(width: 24, height: 24)
                .padding(4)
                .overlay { Circle().stroke(Color.accentColor, lineWidth: isChosen ? 2.5 : 0) }
        }
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    // MARK: Size

    /// Nil for everything that has no size of its own.
    private var sizes: [Double]? {
        if let selection = editor.selection {
            switch selection.content {
            case .text: return Self.textSizes
            case .rectangle, .ellipse, .line, .drawing: return Self.lineWidths
            default: return nil
            }
        }
        if editor.tool?.hasTextSize == true { return Self.textSizes }
        return editor.tool?.hasLineWidth == true ? Self.lineWidths : nil
    }

    private func sizeMenu(_ sizes: [Double]) -> some View {
        let isText = sizes == Self.textSizes
        return Menu {
            ForEach(sizes, id: \.self) { size in
                Button {
                    editor.setSize(size)
                } label: {
                    if abs(editor.style.size - size) < 0.1 {
                        Label(size.formatted(), systemImage: "checkmark")
                    } else {
                        Text(size.formatted())
                    }
                }
            }
        } label: {
            Label(
                editor.style.size.formatted(.number.precision(.fractionLength(0...1))),
                systemImage: isText ? "textformat.size" : "lineweight"
            )
            .labelStyle(.titleAndIcon)
            .monospacedDigit()
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 8)
        .accessibilityLabel(isText ? "Size of the letters" : "Width of the line")
    }

    // MARK: Selected mark

    @ViewBuilder private func buttons(for selection: PDFMark) -> some View {
        Group {
            if selection.text != nil {
                Button("Change the words", systemImage: "character.cursor.ibeam") {
                    editor.question = .change(selection)
                }
            }
            if selection.canMove {
                Button("Duplicate", systemImage: "plus.square.on.square") { editor.duplicateSelection() }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { editor.deleteSelection() }
                .keyboardShortcut(.delete, modifiers: [])
        }
        .labelStyle(.iconOnly)
    }

    // MARK: Stamp

    private var stampMenu: some View {
        Menu {
            ForEach(PDFTool.stamps, id: \.self) { words in Button(words) { editor.stamp = words } }
            Button("Other words", systemImage: "character.cursor.ibeam") {
                stamp = ""
                isAskingForStamp = true
            }
        } label: {
            Label(editor.stamp, systemImage: "chevron.up.chevron.down").lineLimit(1).frame(minHeight: 44)
        }
        .padding(.horizontal, 8)
        .accessibilityLabel("Words of the stamp: \(editor.stamp)")
    }
}

extension Color {
    init(_ color: PDFColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.opacity)
    }
}

extension PDFColor {
    fileprivate var title: String {
        switch self {
        case .black: "Black"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .violet: "Violet"
        default: "Other colour"
        }
    }
}
