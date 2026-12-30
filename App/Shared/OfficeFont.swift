import UIKit

/// The fonts of Office files on this device.
enum OfficeFont {
    // SAFETY: several threads may use an NSCache at once, and a font never changes.
    nonisolated(unsafe) private static let fonts = NSCache<NSString, UIFont>()
    /// The font of the system is a little wider than those of Office.
    private static let systemScale = 0.92

    static func font(_ name: String, size: Double, isBold: Bool, isItalic: Bool) -> UIFont {
        let key = "\(name)|\(size)|\(isBold)|\(isItalic)" as NSString
        if let font = fonts.object(forKey: key) { return font }
        let plain = UIFont(name: name, size: size) ?? replacement(of: name, size: size)
        var traits = plain.fontDescriptor.symbolicTraits
        if isBold { traits.insert(.traitBold) }
        if isItalic { traits.insert(.traitItalic) }
        let font = plain.fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: 0) } ?? plain
        fonts.setObject(font, forKey: key)
        return font
    }

    /// iOS does not have Calibri, Aptos and many others.
    private static func replacement(of name: String, size: Double) -> UIFont {
        let font = UIFont.systemFont(ofSize: size * systemScale), name = name.lowercased()
        func isOne(of words: [String]) -> Bool { words.contains { name.contains($0) } }
        var design = UIFontDescriptor.SystemDesign.default
        if isOne(of: ["cambria", "garamond", "serif", "roman"]) { design = .serif }
        if isOne(of: ["consolas", "mono", "courier"]) { design = .monospaced }
        guard design != .default, let descriptor = font.fontDescriptor.withDesign(design) else { return font }
        return UIFont(descriptor: descriptor, size: 0)
    }
}
