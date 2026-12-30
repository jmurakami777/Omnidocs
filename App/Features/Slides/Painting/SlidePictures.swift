import CoreGraphics
import Foundation
import ImageIO
import OOXMLCore
import SlideCore

/// The pictures of a presentation, ready to be painted. They are read again when the memory was needed.
final class SlidePictures: Sendable {
    private final class Entry {
        let image: CGImage?
        init(_ image: CGImage?) { self.image = image }
    }

    /// In pixels. More cannot be seen on any screen of a slide.
    private static let longestSide = 2_600

    // SAFETY: several threads may use an NSCache at once, and its pictures never change.
    nonisolated(unsafe) private let known = NSCache<NSString, Entry>()

    init() { known.totalCostLimit = 200_000_000 }

    /// Nil when iOS does not know the format, such as the drawings of old versions of Windows.
    func image(_ part: PartName, of deck: Deck) -> CGImage? {
        let key = deck.pictureKey(part) as NSString
        if let entry = known.object(forKey: key) { return entry.image }
        let image = Self.read(try? deck.data(of: part))
        known.setObject(Entry(image), forKey: key, cost: image.map { $0.bytesPerRow * $0.height } ?? 0)
        return image
    }

    private static func read(_ data: Data?) -> CGImage? {
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: false,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
