import ImageIO
import UniformTypeIdentifiers

enum PictureError: LocalizedError {
    case unreadable

    var errorDescription: String? { "This picture cannot be read. Pictures of the types JPEG, PNG and HEIC work." }
}

/// Reads every picture that iOS knows. The new one is upright, not larger than a page needs, and knows nothing about
/// the place where a photo was taken.
extension PictureFile {
    /// In pixels. About 200 for each inch of a page.
    private static let longestSide = 2400
    private static let quality = 0.85
    /// A photo in this format can become very large.
    private static let largestPNG = 3_000_000

    init(_ url: URL) throws {
        let isGranted = url.startAccessingSecurityScopedResource()
        defer { if isGranted { url.stopAccessingSecurityScopedResource() } }
        try self.init(CGImageSourceCreateWithURL(url as CFURL, nil))
    }

    init(_ data: Data) throws { try self.init(CGImageSourceCreateWithData(data as CFData, nil)) }

    private init(_ source: CGImageSource?) throws {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.longestSide,
        ]
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw PictureError.unreadable
        }
        let known = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        guard let picture = Self.encoded(image, type, isClear: known[kCGImagePropertyHasAlpha] as? Bool == true) else {
            throw PictureError.unreadable
        }
        func number(_ key: CFString) -> Double { (known[key] as? NSNumber)?.doubleValue ?? 0 }
        let sides = max(number(kCGImagePropertyPixelWidth), number(kCGImagePropertyPixelHeight))
        let dots = number(kCGImagePropertyDPIWidth)
        let scale = sides / Double(max(image.width, image.height)) * 72 / (dots >= 36 ? dots : 72)
        self.init(
            data: picture.data, kind: picture.kind,
            width: Double(image.width) * scale, height: Double(image.height) * scale
        )
    }

    /// Drawings and screenshots stay exact, photos do not need that.
    private static func encoded(_ image: CGImage, _ type: UTType?, isClear: Bool) -> (data: Data, kind: String)? {
        if isClear || type == .png || type == .gif, let drawing = written(image, as: .png),
           isClear || drawing.count <= largestPNG {
            return (drawing, "png")
        }
        return written(image, as: .jpeg).map { ($0, "jpeg") }
    }

    private static func written(_ image: CGImage, as type: UTType) -> Data? {
        let data = NSMutableData()
        let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        guard let target else { return nil }
        // Word shows the colours of a new iPhone only in this way.
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality, kCGImageDestinationOptimizeColorForSharing: true,
        ]
        CGImageDestinationAddImage(target, image, options as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }
}
