#if canImport(UIKit)
import PDFCore
import PDFKit
import UIKit
import Vision

extension PDFPage {
    /// In points per inch. Office documents stay easy to read, and a page needs about 150 KB.
    private static let resolution = 200.0, recognitionResolution = 300.0
    /// Large plans would need more memory than an iPhone has.
    private static let longestSide = 5_000.0
    private static let quality = 0.8

    /// What is visible, in the units of the page.
    private var visibleArea: PDFArea { PDFArea(bounds(for: .cropBox)) }

    /// The page as a picture, with everything that lies on it.
    /// - Parameter isUpright: as people see it. Otherwise in the directions of the page itself.
    private func picture(resolution: Double, isUpright: Bool, covers: [PDFArea] = []) throws -> CGImage {
        let old = rotation
        if !isUpright { rotation = 0 }
        defer { rotation = old }
        let area = visibleArea, size = area.size(turn: rotation)
        let scale = min(resolution / 72, Self.longestSide / max(size.width, size.height, 1))
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw PDFError.tooMuchMemory }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: Double(width) / size.width, y: Double(height) / size.height)
        context.saveGState()
        draw(with: .cropBox, to: context)
        context.restoreGState()
        context.translateBy(x: -area.x, y: -area.y)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(covers.map { $0.rect })
        guard let image = context.makeImage() else { throw PDFError.tooMuchMemory }
        return image
    }

    func picture(as format: PDFPictureFormat, resolution: Double) throws -> Data {
        let image = UIImage(cgImage: try picture(resolution: resolution, isUpright: true))
        let data = switch format {
        case .png: image.pngData()
        case .jpeg: image.jpegData(compressionQuality: Self.quality)
        }
        guard let data else { throw PDFError.tooMuchMemory }
        return data
    }

    // MARK: Redaction

    func covering(_ covers: [PDFArea]) throws -> PDFCoveredPage {
        var left: [PDFWord] = [], covered: [String] = []
        for word in wordsOnPage() {
            if covers.contains(where: { word.area.isCovered(by: $0) }) {
                covered.append(word.text)
            } else {
                left.append(PDFWord(text: word.text, corners: word.area.corners(turn: rotation)))
            }
        }
        // Answers and notes are not a part of the text of a page.
        for mark in annotations {
            let area = PDFArea(mark.bounds)
            guard covers.contains(where: { area.intersection(with: $0) != nil }) else { continue }
            covered += [mark.widgetStringValue, mark.contents].compactMap(\.self).filter { !$0.isEmpty }
        }
        let image = try picture(resolution: Self.resolution, isUpright: false, covers: covers)
        guard let data = UIImage(cgImage: image).jpegData(compressionQuality: Self.quality) else {
            throw PDFError.tooMuchMemory
        }
        return PDFCoveredPage(image: data, words: left, covered: covered)
    }

    /// The text of the page with the place of every word.
    private func wordsOnPage() -> [(text: String, area: PDFArea)] {
        let text = (string ?? "") as NSString
        var words: [(text: String, area: PDFArea)] = [], start = 0
        while start < text.length {
            let rest = NSRange(location: start, length: text.length - start)
            let gap = text.rangeOfCharacter(from: .whitespacesAndNewlines, range: rest)
            let end = gap.location == NSNotFound ? text.length : gap.location
            let range = NSRange(location: start, length: end - start)
            if range.length > 0, let area = selection(for: range)?.bounds(for: self), !area.isEmpty {
                words.append((text.substring(with: range), PDFArea(area)))
            }
            start = end + max(1, gap.length)
        }
        return words
    }

    // MARK: Text recognition

    func recognizedWords(languages: [String]) throws -> [PDFWord] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = languages.isEmpty
        if !languages.isEmpty { request.recognitionLanguages = languages }
        let image = try picture(resolution: Self.recognitionResolution, isUpright: true)
        try VNImageRequestHandler(cgImage: image).perform([request])
        let area = visibleArea, turn = rotation
        return (request.results ?? []).compactMap { $0.topCandidates(1).first }.flatMap { line in
            line.words.map { text, corners in
                PDFWord(text: text, corners: corners.map { area.point(at: $0, turn: turn) })
            }
        }
    }
}

extension VNRecognizedText {
    /// The corners are parts of the picture, counted from its lower left corner.
    fileprivate var words: [(text: String, corners: [PDFPoint])] {
        string.split(whereSeparator: \.isWhitespace).compactMap { word in
            guard let box = try? boundingBox(for: word.startIndex..<word.endIndex) else { return nil }
            return (String(word), [box.bottomLeft, box.bottomRight, box.topRight, box.topLeft].map { PDFPoint($0) })
        }
    }
}

extension PDFArea {
    /// One covered letter is enough. But the boxes of two lines overlap a little, so a touch is not.
    fileprivate func isCovered(by cover: PDFArea) -> Bool {
        guard let part = intersection(with: cover) else { return false }
        let isSideways = height > width
        let across = isSideways ? part.width / width : part.height / height
        let along = isSideways ? part.height : part.width
        return across > 0.25 && along > min(1, max(width, height) / 2)
    }
}
#endif
