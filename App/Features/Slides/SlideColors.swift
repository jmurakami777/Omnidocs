import SlideCore
import SwiftUI

/// A colour that somebody can choose, from the theme or a fixed one.
struct SlideColorChoice: Identifiable {
    let title: String
    let paint: SlidePaint
    let color: Color
    /// What the painter would show, to find the chosen one.
    let shown: SlideColor

    var id: String { title }
}

/// Where a colour goes.
enum SlidePalette: Hashable {
    case letters, marker, fill, line

    var title: String {
        switch self {
        case .letters: "Colour of the text"
        case .marker: "Marker"
        case .fill: "Colour of the shape"
        case .line: "Colour of the line"
        }
    }

    var symbol: String {
        switch self {
        case .letters: "character"
        case .marker: "highlighter"
        case .fill: "paintbrush"
        case .line: "pencil.line"
        }
    }

    /// Letters always have a colour.
    var canBeEmpty: Bool { self != .letters }

    private static let themeColors: [(title: String, name: String, light: Double)] = [
        ("Text", "tx1", 0), ("Background", "bg1", 0), ("Second text", "tx2", 0), ("Second background", "bg2", 0),
        ("Accent 1", "accent1", 0), ("Accent 2", "accent2", 0), ("Accent 3", "accent3", 0),
        ("Accent 4", "accent4", 0), ("Accent 5", "accent5", 0), ("Accent 6", "accent6", 0),
        ("Pale accent 1", "accent1", 0.8), ("Pale accent 2", "accent2", 0.8), ("Dark accent 1", "accent1", -0.5),
    ]

    private static let fixedColors: [(title: String, rgb: UInt32)] = [
        ("Black", 0x000000), ("Grey", 0x7F7F7F), ("Light grey", 0xD9D9D9), ("White", 0xFFFFFF), ("Dark red", 0xC00000),
        ("Red", 0xFF0000), ("Orange", 0xFFC000), ("Yellow", 0xFFFF00), ("Light green", 0x92D050), ("Green", 0x00B050),
        ("Light blue", 0x00B0F0), ("Blue", 0x0070C0), ("Dark blue", 0x002060), ("Violet", 0x7030A0),
    ]

    /// Those of the theme first, because they change with it.
    @MainActor
    static func colors(of model: SlideModel) -> [SlideColorChoice] {
        var all: [SlideColorChoice] = []
        for one in themeColors {
            let paint = SlidePaint.theme(one.name, light: one.light)
            guard let color = model.deck?.color(paint, on: model.slide) else { continue }
            all.append(.init(title: one.title, paint: paint, color: Color(uiColor: UIColor(color)), shown: color))
        }
        for one in fixedColors {
            let shown = SlideColor(one.rgb), color = Color(uiColor: UIColor(shown))
            all.append(.init(title: one.title, paint: .rgb(one.rgb), color: color, shown: shown))
        }
        return all
    }

    /// What the chosen letters or shapes have now.
    @MainActor
    func current(in model: SlideModel) -> SlideColor? {
        switch self {
        case .letters: return model.letters?.color
        case .marker: return model.letters?.marker
        case .fill: if case .color(let color)? = model.chosen?.fill { return color } else { return nil }
        case .line: return model.chosen?.line?.color
        }
    }
}

/// A symbol with the current colour below it. It opens the strip with all colours.
struct SlideColorButton: View {
    let palette: SlidePalette
    let current: SlideColor?
    @Binding var open: SlidePalette?

    var body: some View {
        Button { open = open == palette ? nil : palette } label: {
            VStack(spacing: 3) {
                Image(systemName: palette.symbol).frame(height: 18)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(current.map { Color(uiColor: UIColor($0)) } ?? .clear)
                    .stroke(Theme.quiet.opacity(0.6), lineWidth: 0.5)
                    .frame(width: 20, height: 4)
            }
        }
        .background(open == palette ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
        .accessibilityLabel(palette.title)
        .accessibilityIdentifier("palette.\(palette)")
    }
}

/// All colours in one line above the other buttons. A window of its own would close the keyboard.
struct SlideColorStrip: View {
    let palette: SlidePalette
    let colors: [SlideColorChoice]
    let current: SlideColor?
    let choose: (SlidePaint) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                if palette.canBeEmpty {
                    Button("None") { choose(.none) }
                        .font(.subheadline.weight(.medium))
                        .padding(.trailing, 8)
                }
                ForEach(colors) { color in button(color) }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(palette.title)
    }

    private func button(_ color: SlideColorChoice) -> some View {
        let isChosen = color.shown.rgb == current?.rgb
        return Button { choose(color.paint) } label: {
            Circle()
                .fill(color.color)
                .stroke(Theme.paperEdge, lineWidth: 1)
                .frame(width: 26, height: 26)
                .padding(4)
                .overlay { Circle().stroke(Color.accentColor, lineWidth: isChosen ? 2.5 : 0) }
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
