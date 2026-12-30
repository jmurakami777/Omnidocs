import SwiftUI

/// A colour with the name that a file uses for it.
struct WordColor: Identifiable {
    /// Six digits, or for the marker one of Word's names.
    let value: String
    let title: String
    let color: Color

    var id: String { value }

    init(_ value: String, _ title: String, hex: String? = nil) {
        let number = UInt32(hex ?? value, radix: 16) ?? 0
        self.value = value
        self.title = title
        color = Color(light: number, dark: number)
    }
}

/// The colours that somebody can choose from.
enum WordPalette {
    case text, marker
    /// Of the letters and of the background of cells in a table.
    case letters, fill

    var title: String {
        switch self {
        case .text, .letters: "Colour of the text"
        case .marker: "Marker"
        case .fill: "Colour of the cells"
        }
    }

    var symbol: String {
        switch self {
        case .text, .letters: "character"
        case .marker: "highlighter"
        case .fill: "paintbrush"
        }
    }

    /// What is there without a colour.
    var none: String {
        switch self {
        case .text, .marker: "As in the style"
        case .letters: "Automatic"
        case .fill: "None"
        }
    }

    var colors: [WordColor] {
        switch self {
        case .text, .letters: Self.textColors
        case .marker: Self.markerColors
        case .fill: Self.fillColors
        }
    }

    /// Those that Word calls standard, and some shades of grey.
    private static let textColors = [
        WordColor("000000", "Black"), WordColor("404040", "Dark grey"), WordColor("7F7F7F", "Grey"),
        WordColor("BFBFBF", "Light grey"), WordColor("FFFFFF", "White"), WordColor("C00000", "Dark red"),
        WordColor("FF0000", "Red"), WordColor("FFC000", "Orange"), WordColor("FFFF00", "Yellow"),
        WordColor("92D050", "Light green"), WordColor("00B050", "Green"), WordColor("00B0F0", "Light blue"),
        WordColor("0070C0", "Blue"), WordColor("002060", "Dark blue"), WordColor("7030A0", "Violet"),
    ]

    /// Pale ones first, because black letters can be read on them.
    private static let fillColors = [
        WordColor("FFF2CC", "Pale yellow"), WordColor("E2EFDA", "Pale green"), WordColor("DDEBF7", "Pale blue"),
        WordColor("FCE4D6", "Pale orange"), WordColor("EDEDED", "Pale grey"), WordColor("E4DFEC", "Pale violet"),
        WordColor("1C7A3B", "Office green"),
    ] + textColors

    private static let markerColors = [
        WordColor("yellow", "Yellow", hex: "FFFF00"), WordColor("green", "Green", hex: "00FF00"),
        WordColor("cyan", "Light blue", hex: "00FFFF"), WordColor("magenta", "Pink", hex: "FF00FF"),
        WordColor("red", "Red", hex: "FF0000"), WordColor("lightGray", "Light grey", hex: "C0C0C0"),
        WordColor("darkYellow", "Dark yellow", hex: "808000"), WordColor("darkGreen", "Dark green", hex: "008000"),
        WordColor("darkCyan", "Teal", hex: "008080"), WordColor("darkBlue", "Dark blue", hex: "000080"),
    ]
}

/// A symbol with the current colour below it. It opens the strip with all colours.
struct WordColorButton: View {
    let palette: WordPalette
    /// Nil when the selected text has several.
    let chosen: String?
    @Binding var open: WordPalette?

    var body: some View {
        Button { open = open == palette ? nil : palette } label: {
            VStack(spacing: 3) {
                Image(systemName: palette.symbol).frame(height: 18)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(palette.colors.first { $0.value == chosen }?.color ?? .clear)
                    .stroke(Theme.quiet.opacity(0.6), lineWidth: 0.5)
                    .frame(width: 20, height: 4)
            }
        }
        .background(open == palette ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
        .accessibilityLabel(palette.title)
    }
}

/// All colours in one line above the other buttons. A window of its own would close the keyboard.
struct WordColorStrip: View {
    let palette: WordPalette
    let chosen: String?
    /// Nil: as the style wants it.
    let choose: (String?) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                Button(palette.none) { choose(nil) }
                    .font(.subheadline.weight(.medium))
                    .padding(.trailing, 8)
                ForEach(palette.colors) { color in button(color) }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .labelStyle(.titleOnly)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(palette.title)
    }

    private func button(_ color: WordColor) -> some View {
        Button { choose(color.value) } label: {
            Circle()
                .fill(color.color)
                .stroke(Theme.paperEdge, lineWidth: 1)
                .frame(width: 26, height: 26)
                .padding(4)
                .overlay { Circle().stroke(Color.accentColor, lineWidth: color.value == chosen ? 2.5 : 0) }
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(color.value == chosen ? .isSelected : [])
    }
}
