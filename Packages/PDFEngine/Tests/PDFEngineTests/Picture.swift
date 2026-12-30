#if canImport(UIKit)
import PDFCore
import PDFKit
import Testing
import UIKit

/// A page as points of colour, one for each unit of the page.
struct Picture {
    struct Color {
        let red, green, blue: Double

        var isWhite: Bool { min(red, green, blue) > 0.97 }
        var isDark: Bool { max(red, green, blue) < 0.45 }
        var isRed: Bool { red > 0.6 && max(green, blue) < 0.5 }
        var isBlue: Bool { blue > 0.6 && red < 0.4 }
        var isYellow: Bool { min(red, green) > 0.7 && blue < 0.5 }
    }

    let width, height: Int
    private let bytes: [UInt8]

    init(_ page: PDFPage) throws {
        let box = page.bounds(for: .cropBox), isSideways = page.rotation % 180 != 0
        let width = Int(isSideways ? box.height : box.width), height = Int(isSideways ? box.width : box.height)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            page.draw(with: .cropBox, to: context)
        }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// Counted from the lower left corner, like everything on a page.
    func color(x: Double, y: Double) -> Color {
        let column = min(max(Int(x), 0), width - 1), row = min(max(height - 1 - Int(y), 0), height - 1)
        let place = 4 * (row * width + column)
        return Color(
            red: Double(bytes[place]) / 255, green: Double(bytes[place + 1]) / 255, blue: Double(bytes[place + 2]) / 255
        )
    }

    func colors(in area: PDFArea) -> [Color] {
        stride(from: area.y, to: area.top, by: 1).flatMap { y in
            stride(from: area.x, to: area.right, by: 1).map { color(x: $0, y: y) }
        }
    }

    /// The part of the points that are clearly different.
    func difference(from other: Picture) -> Double {
        guard bytes.count == other.bytes.count, !bytes.isEmpty else { return 1 }
        let different = zip(bytes, other.bytes).filter { abs(Int($0) - Int($1)) > 60 }.count
        return Double(different) / Double(bytes.count)
    }
}
#endif
