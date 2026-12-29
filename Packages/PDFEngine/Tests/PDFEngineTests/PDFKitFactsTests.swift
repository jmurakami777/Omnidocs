#if canImport(PDFKit)
import PDFCore
import PDFKit
import PDFSecurity
import PencilKit
import Testing
import Vision

/// Not a test of our code: finds out what PDFKit does with a file. Read the lines with "FACT".
@Suite(.serialized)
struct PDFKitFactsTests {
    private let folder: URL

    init() throws {
        let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] ?? NSTemporaryDirectory()
        folder = URL(fileURLWithPath: place)
    }

    private func fact(_ name: String, _ value: Any?) {
        print("FACT \(name): \(value.map { "\($0)" } ?? "nil")".replacingOccurrences(of: "\n", with: "|"))
    }

    private func sample(_ name: String, in subdirectory: String = "Samples") throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: "pdf", subdirectory: subdirectory))
    }

    private func rich() throws -> PDFDocument { try #require(PDFDocument(url: sample("rich"))) }

    private func save(_ document: PDFDocument, _ name: String) throws -> PDFDocument {
        let url = folder.appendingPathComponent("fact-\(name).pdf")
        try? FileManager.default.removeItem(at: url)
        fact("\(name) written", document.write(to: url))
        fact("\(name) size", try FileManager.default.attributesOfItem(atPath: url.path)[.size])
        return try #require(PDFDocument(url: url))
    }

    private func describe(_ document: PDFDocument, _ name: String) {
        fact("\(name) pages", document.pageCount)
        fact("\(name) labels", (0..<document.pageCount).map { document.page(at: $0)?.label ?? "-" })
        fact("\(name) attributes", document.documentAttributes)
        fact("\(name) version", "\(document.majorVersion).\(document.minorVersion)")
        func walk(_ outline: PDFOutline, _ depth: Int) {
            for index in 0..<outline.numberOfChildren {
                guard let child = outline.child(at: index) else { continue }
                let page = child.destination?.page.map { document.index(for: $0) }
                let action = child.action.map { "\(type(of: $0)) \(($0 as? PDFActionGoTo)?.destination.page != nil)" }
                fact("\(name) outline", "\(depth) \(child.label ?? "-") page \(page ?? -1) \(action ?? "no action")")
                walk(child, depth + 1)
            }
        }
        if let root = document.outlineRoot { walk(root, 0) } else { fact("\(name) outline", "none") }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            fact("\(name) page \(index)", "rotation \(page.rotation) media \(page.bounds(for: .mediaBox)) crop "
                + "\(page.bounds(for: .cropBox)) text \(page.string?.prefix(60) ?? "nil")")
            for item in page.annotations {
                fact("\(name) annotation \(index)", "\(item.type ?? "-") field \(item.fieldName ?? "-") kind "
                    + "\(item.widgetFieldType.rawValue) value \(item.widgetStringValue ?? "nil") button "
                    + "\(item.buttonWidgetState.rawValue) on \(item.buttonWidgetStateString) contents "
                    + "\(item.contents ?? "nil") name \(item.value(forAnnotationKey: .name) ?? "nil") choices "
                    + "\(item.choices ?? []) values \(item.values ?? []) url \(item.url?.absoluteString ?? "nil") "
                    + "destination \(item.destination?.page != nil) action \(item.action.map { "\(type(of: $0))" } ?? "-") "
                    + "multiline \(item.isMultiline) max \(item.maximumLength) read-only \(item.isReadOnly)")
            }
        }
    }

    @Test func keepsWhatItDoesNotKnow() throws {
        let document = try rich()
        describe(document, "original")
        fact("original keys", document.page(at: 0)?.annotations.first?.annotationKeyValues.keys.map { "\($0)" }.sorted())
        fact("date keys", document.page(at: 0)?.annotations.first { $0.fieldName == "date" }?.annotationKeyValues)
        describe(try save(document, "copy"), "copy")
        let data = try #require(document.dataRepresentation())
        try data.write(to: folder.appendingPathComponent("fact-data.pdf"))
        fact("data size", data.count)
    }

    @Test func changesAForm() throws {
        let document = try rich()
        let page = try #require(document.page(at: 0))
        for item in page.annotations {
            switch item.fieldName {
            case "name": item.widgetStringValue = "Aýna Öwezowa / Иван / 김민수"
            case "agree": item.buttonWidgetState = .onState
            case "size": if item.buttonWidgetStateString == "large" { item.buttonWidgetState = .onState }
            case "country": item.widgetStringValue = "Korea"
            case "topics": item.widgetStringValue = "Trade"
            case "date": item.widgetStringValue = "30.12.2026"
            default: break
            }
        }
        describe(try save(document, "form"), "form")
    }

    @Test func addsAnnotations() throws {
        let document = try rich()
        let page = try #require(document.page(at: 1))
        fact("annotations before", page.annotations.count)
        page.annotations.first { $0.type == "Highlight" }?.color = .systemPink

        func add(_ kind: PDFAnnotationSubtype, _ area: CGRect, _ change: (PDFAnnotation) -> Void) {
            let item = PDFAnnotation(bounds: area, forType: kind, withProperties: nil)
            item.setValue(UUID().uuidString, forAnnotationKey: .name)
            item.userName = "Öwez"
            change(item)
            page.addAnnotation(item)
        }
        let line = CGRect(x: 72, y: 712, width: 150, height: 16)
        let corners = [CGPoint(x: 0, y: 16), CGPoint(x: 150, y: 16), .zero, CGPoint(x: 150, y: 0)]
        for (index, kind) in [PDFAnnotationSubtype.highlight, .underline, .strikeOut].enumerated() {
            add(kind, line.offsetBy(dx: 0, dy: CGFloat(index) * -30)) {
                $0.quadrilateralPoints = corners.map { NSValue(cgPoint: $0) }
                $0.color = [.systemYellow, .systemGreen, .systemRed][index]
            }
        }
        add(.text, CGRect(x: 300, y: 600, width: 24, height: 24)) {
            $0.contents = "Bellik. Заметка. 메모."
            $0.iconType = .note
            $0.color = .systemOrange
        }
        add(.freeText, CGRect(x: 72, y: 500, width: 300, height: 60)) {
            $0.contents = "Türkmençe ň ý ž. Русский ё щ. 한국어 문서."
            $0.font = .systemFont(ofSize: 16)
            $0.fontColor = .black
            $0.color = .clear
        }
        for (index, kind) in [PDFAnnotationSubtype.square, .circle, .line].enumerated() {
            add(kind, CGRect(x: 72 + index * 120, y: 380, width: 100, height: 80)) {
                $0.color = .systemBlue
                let border = PDFBorder()
                border.lineWidth = 3
                $0.border = border
                if kind == .line {
                    $0.startPoint = CGPoint(x: 5, y: 5)
                    $0.endPoint = CGPoint(x: 95, y: 75)
                    $0.endLineStyle = .closedArrow
                }
            }
        }
        add(.ink, CGRect(x: 72, y: 260, width: 200, height: 100)) {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 5, y: 5))
            path.addCurve(to: CGPoint(x: 190, y: 90), controlPoint1: CGPoint(x: 60, y: 120), controlPoint2: CGPoint(x: 120, y: -40))
            $0.add(path)
            $0.color = .systemPurple
        }
        page.addAnnotation(DrawnStamp(bounds: CGRect(x: 320, y: 260, width: 180, height: 90), forType: .stamp, withProperties: nil))
        let saved = try save(document, "annotations")
        describe(saved, "annotations")

        // Taking away what is in the file already.
        let other = try #require(saved.page(at: 1))
        for item in other.annotations where item.type == "Highlight" || item.type == "Stamp" { other.removeAnnotation(item) }
        describe(try save(saved, "removed"), "removed")
    }

    @Test func mergesAndArranges() throws {
        let first = try rich(), second = try rich()
        for index in 0..<second.pageCount {
            guard let page = second.page(at: index)?.copy() as? PDFPage else { continue }
            first.insert(page, at: first.pageCount)
        }
        describe(try save(first, "merged"), "merged")

        let arranged = try rich()
        arranged.exchangePage(at: 0, withPageAt: 2)
        arranged.removePage(at: 1)
        arranged.page(at: 0)?.rotation = 180
        arranged.page(at: 1)?.setBounds(CGRect(x: 50, y: 400, width: 300, height: 400), for: .cropBox)
        describe(try save(arranged, "arranged"), "arranged")

        let empty = PDFDocument()
        if let page = second.page(at: 0) { empty.insert(page, at: 0) }
        describe(try save(empty, "extracted"), "extracted")
    }

    @Test func handlesProtection() async throws {
        let protector = PDFProtector()
        let files = [
            ("rc4-40", "user", "owner"), ("rc4-128", "müdir", "owner"), ("aes-128", "user", "owner"),
            ("rc4-filter", "", "owner"), ("aes-256", "пароль", "비밀번호"),
        ]
        for (name, user, owner) in files {
            for (role, password) in [("user", user), ("owner", owner)] {
                let document = try #require(PDFDocument(url: sample(name, in: "Protected")))
                fact("\(name) before", "encrypted \(document.isEncrypted) locked \(document.isLocked)")
                let isOpen = document.unlock(withPassword: password)
                fact("\(name) \(role)", "opens \(isOpen) locked \(document.isLocked) status "
                    + "\(document.permissionsStatus.rawValue) copy \(document.allowsCopying) print \(document.allowsPrinting) "
                    + "change \(document.allowsDocumentChanges) forms \(document.allowsFormFieldEntry) "
                    + "text \(document.page(at: 0)?.string ?? "nil")")
                let url = folder.appendingPathComponent("fact-\(name)-\(role).pdf")
                try? FileManager.default.removeItem(at: url)
                fact("\(name) \(role) written", document.write(to: url))
                for test in ["", password] {
                    do {
                        let protection = try await protector.protection(of: url, password: test)
                        fact("\(name) \(role) copy with '\(test)'", protection.map { "\($0)" } ?? "not protected")
                    } catch {
                        fact("\(name) \(role) copy with '\(test)'", error)
                    }
                }
            }
        }
        // Written by qpdf.
        let ours = folder.appendingPathComponent("fact-ours.pdf")
        try? FileManager.default.removeItem(at: ours)
        try await protector.protect(
            sample("rich"), password: nil,
            with: PDFPasswords(opening: "Açar 열쇠", changing: "ключ", permissions: [.printing, .copying]), to: ours
        ) { _ in }
        let document = try #require(PDFDocument(url: ours))
        fact("ours", "locked \(document.isLocked) wrong \(document.unlock(withPassword: "a")) right "
            + "\(document.unlock(withPassword: "Açar 열쇠")) copy \(document.allowsCopying) change \(document.allowsDocumentChanges)")
        describe(document, "ours")
        // Written by PDFKit.
        let theirs = folder.appendingPathComponent("fact-theirs.pdf")
        try? FileManager.default.removeItem(at: theirs)
        fact("theirs written", try rich().write(to: theirs, withOptions: [
            .userPasswordOption: "a", .ownerPasswordOption: "b",
        ]))
        fact("theirs", try await protector.protection(of: theirs, password: "a").map { "\($0)" })
    }

    @Test func turnsPagesIntoPictures() throws {
        let document = try rich()
        let page = try #require(document.page(at: 1))
        let size = page.bounds(for: .cropBox).size
        for (name, scale) in [("150", 150.0 / 72), ("200", 200.0 / 72)] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = true
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                context.cgContext.translateBy(x: 0, y: size.height)
                context.cgContext.scaleBy(x: 1, y: -1)
                page.draw(with: .cropBox, to: context.cgContext)
            }
            let picture = try #require(PDFPage(image: image, options: [
                .mediaBox: CGRect(origin: .zero, size: size), .compressionQuality: 0.8,
            ]))
            let copy = try rich()
            copy.removePage(at: 1)
            copy.insert(picture, at: 1)
            let saved = try save(copy, "raster-\(name)")
            fact("raster \(name)", "box \(saved.page(at: 1)?.bounds(for: .mediaBox) ?? .null) text '\(saved.page(at: 1)?.string ?? "nil")'")
        }
    }

    @Test func recognisesText() throws {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        fact("languages accurate", try request.supportedRecognitionLanguages())
        request.recognitionLevel = .fast
        fact("languages fast", try request.supportedRecognitionLanguages())
        fact("revision", request.revision)

        let size = CGSize(width: 1200, height: 400)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, text) in ["Türkmenistanyň Daşary işler ministrligi", "Министерство иностранных дел", "대한민국 외교부 문서"].enumerated() {
                text.draw(at: CGPoint(x: 40, y: 40 + index * 110), withAttributes: [.font: UIFont.systemFont(ofSize: 48)])
            }
        }
        for languages in [["ko-KR", "en-US"], ["ru-RU", "en-US"], ["tr-TR", "en-US"], ["en-US", "ru-RU", "ko-KR", "tr-TR"]] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = languages
            do {
                try VNImageRequestHandler(cgImage: #require(image.cgImage)).perform([request])
                fact("read as \(languages)", (request.results ?? []).map { $0.topCandidates(1).first?.string ?? "-" })
            } catch {
                fact("read as \(languages)", error)
            }
        }
    }

    @Test func isQuickEnough() throws {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
        let data = renderer.pdfData { context in
            for page in 1...400 {
                context.beginPage()
                for line in 0..<40 {
                    "Page \(page), line \(line): the quick brown fox jumps over the lazy dog".draw(
                        at: CGPoint(x: 50, y: 40 + line * 19), withAttributes: [.font: UIFont.systemFont(ofSize: 12)]
                    )
                }
            }
        }
        let url = folder.appendingPathComponent("fact-long.pdf")
        try data.write(to: url)
        let clock = ContinuousClock()
        var document = PDFDocument()
        fact("open 400 pages", clock.measure { document = PDFDocument(url: url) ?? document })
        var length = 0
        fact("text of 400 pages", clock.measure {
            for index in 0..<document.pageCount { length += document.page(at: index)?.string?.count ?? 0 }
        })
        fact("characters", length)
        fact("40 thumbnails", clock.measure {
            for index in 0..<40 { _ = document.page(at: index)?.thumbnail(of: CGSize(width: 200, height: 280), for: .cropBox) }
        })
        fact("write 400 pages", clock.measure { _ = document.write(to: folder.appendingPathComponent("fact-long-copy.pdf")) })
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("fact-long-copy.pdf"))
    }
}

/// Everything that PDFKit has no type for is drawn by ourselves.
private final class DrawnStamp: PDFAnnotation {
    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        UIGraphicsPushContext(context)
        context.saveGState()
        context.setStrokeColor(UIColor.systemRed.cgColor)
        context.setLineWidth(3)
        context.stroke(bounds.insetBy(dx: 3, dy: 3))
        context.translateBy(x: bounds.minX + 14, y: bounds.maxY - 22)
        context.scaleBy(x: 1, y: -1)
        "TASSYKLANDY 승인 УТВЕРЖДЕНО".draw(
            in: CGRect(x: 0, y: 0, width: bounds.width - 28, height: bounds.height),
            withAttributes: [.font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: UIColor.systemRed]
        )
        context.restoreGState()
        UIGraphicsPopContext()
    }
}
#endif
