import StorageCore
import SwiftUI

/// White sheets on a quiet desk, with a deep green as the only accent. The other colours always mean a file type.
enum Theme {
    static let desk = Color(light: 0xF2F3EE, dark: 0x121513)
    static let paper = Color(light: 0xFFFFFF, dark: 0x2A2F2C)
    static let paperEdge = Color(light: 0xD5DAD2, dark: 0x4A524D)
    static let star = Color(light: 0xB7791F, dark: 0xF2C14E)
    /// For small details. Easier to read than the grey of the system.
    static let quiet = Color(light: 0x5E6762, dark: 0xA7B0AA)

    /// Large titles look like the heading of a printed document.
    @MainActor
    static func useSerifTitles() {
        let style = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle)
        guard let serif = style.withDesign(.serif)?.withSymbolicTraits(.traitBold) else { return }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFont(descriptor: serif, size: 0)]
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension FileKind {
    var color: Color {
        switch self {
        case .folder: .accentColor
        case .archive: Color(light: 0x8A5A12, dark: 0xE3B05B)
        case .pdf: Color(light: 0xB3261E, dark: 0xFF9A91)
        case .word: Color(light: 0x1F5FBF, dark: 0x93BBFA)
        case .sheet: Color(light: 0x1C7A3B, dark: 0x86D9A0)
        case .slides: Color(light: 0xB84A14, dark: 0xFFB286)
        case .form: Color(light: 0x5B50C4, dark: 0xB9B1FF)
        case .image: Color(light: 0x77399C, dark: 0xD5ABF0)
        case .video: Color(light: 0x9C2A6B, dark: 0xF3A3CE)
        case .audio: Color(light: 0x0B6E83, dark: 0x7FD3E6)
        case .text, .other: Color(light: 0x59625D, dark: 0xBAC4BE)
        }
    }

    var title: String {
        switch self {
        case .folder: "Folders"
        case .archive: "Archives"
        case .pdf: "PDF"
        case .word: "Text documents"
        case .sheet: "Spreadsheets"
        case .slides: "Presentations"
        case .form: "Forms"
        case .text: "Plain text"
        case .image: "Images"
        case .video: "Videos"
        case .audio: "Audio"
        case .other: "Other files"
        }
    }
}

extension TagColor {
    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        case .blue: .blue
        case .purple: .purple
        case .gray: .gray
        }
    }
}
