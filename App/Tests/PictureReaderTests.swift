import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import OmniDocs

@MainActor
struct PictureReaderTests {
    /// Red on the left, blue on the right.
    private func image(_ width: Int, _ height: Int, isClear: Bool = false) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, !isClear)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let picture = renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            if isClear { return }
            UIColor.blue.setFill()
            context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        }
        return try #require(picture.cgImage)
    }

    private func data(_ image: CGImage, _ type: UTType, _ values: [CFString: Any] = [:]) throws -> Data {
        let data = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, image, values as CFDictionary)
        #expect(CGImageDestinationFinalize(target))
        return data as Data
    }

    private func values(_ data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    @Test func turnsPhotosAndForgetsThePlace() throws {
        let photo = try data(image(3000, 1500), .jpeg, [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 37.95, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 58.38, kCGImagePropertyGPSLongitudeRef: "E",
            ],
        ])
        #expect(try values(photo)[kCGImagePropertyGPSDictionary] != nil)
        let picture = try PictureFile(photo)
        #expect(picture.kind == "jpeg" && picture.width == 1500 && picture.height == 3000)
        let new = try values(picture.data)
        #expect(new[kCGImagePropertyPixelWidth] as? Int == 1200 && new[kCGImagePropertyPixelHeight] as? Int == 2400)
        #expect(new[kCGImagePropertyGPSDictionary] == nil)
        #expect([nil, 1].contains(new[kCGImagePropertyOrientation] as? Int))
    }

    @Test func keepsDrawingsExact() throws {
        let drawing = try PictureFile(data(image(40, 20, isClear: true), .png, [
            kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144,
        ]))
        #expect(drawing.kind == "png" && abs(drawing.width - 20) < 0.1 && abs(drawing.height - 10) < 0.1)
        #expect(try values(drawing.data)[kCGImagePropertyHasAlpha] as? Bool == true)
        #expect(try PictureFile(data(image(40, 20), .heic)).kind == "jpeg")
    }

    @Test func refusesEverythingElse() {
        #expect(throws: PictureError.self) { try PictureFile(Data("<svg/>".utf8)) }
        #expect(throws: PictureError.self) { try PictureFile(URL(fileURLWithPath: "/missing.png")) }
        #expect(PictureError.unreadable.localizedDescription.contains("cannot be read"))
    }
}
