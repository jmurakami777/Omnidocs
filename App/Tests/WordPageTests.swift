import Foundation
import Testing
import UIKit
import WordCore
@testable import OmniDocs

/// The editor page in Apple's web view. What does not depend on the browser is tested in `Web/tests`.
@MainActor
@Suite(.serialized)
struct WordPageTests {
    /// A page in a window of its own. Without one it would get no frames, and the app would hear no news.
    @MainActor
    private final class Stage {
        let page = WordPage()
        private(set) var events: [WordPageEvent] = []
        private let window: UIWindow

        init(width: CGFloat = 393, height: CGFloat = 760) throws {
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            let controller = UIViewController()
            controller.view = page.view
            window.rootViewController = controller
            window.makeKeyAndVisible()
            page.onEvent = { [weak self] event in self?.events.append(event) }
        }

        func close() { window.isHidden = true }

        var selection: WordSelection? {
            for case .selection(let selection) in events.reversed() { return selection }
            return nil
        }

        func wait(_ what: Comment, until isDone: () -> Bool) async throws {
            for _ in 0..<100 where !isDone() { try await Task.sleep(for: .milliseconds(100)) }
            try #require(isDone(), what)
        }

        /// The browser changes the page, and the editor reads what has happened, as with a keyboard.
        func type(_ text: String) async throws {
            _ = try await page.view.callAsyncJavaScript("""
                document.querySelector(".ProseMirror").focus();
                await new Promise((go) => setTimeout(go, 100));
                document.execCommand("insertText", false, text);
                """, arguments: ["text": text], contentWorld: .page)
        }

        /// For somebody to look at.
        func picture(_ name: String) async throws {
            guard let folder = WordPageTests.samples else { return }
            // Pictures need a moment.
            try await Task.sleep(for: .seconds(1))
            let image = try await page.view.takeSnapshot(configuration: nil)
            try image.pngData()?.write(to: folder.appending(path: "screen-\(name).png"))
        }
    }

    private static var samples: URL? {
        ProcessInfo.processInfo.environment["SAMPLE_DIR"].map { URL(filePath: $0) }
    }

    /// The simulator can read the files of the Mac.
    private static let rich = URL(filePath: #filePath)
        .appending(path: "../../../Packages/OfficeEngine/Tests/WordCoreTests/Files/rich.docx").standardizedFileURL

    private static func note(_ text: String) throws {
        print(text)
        guard let file = samples?.appending(path: "word-facts.txt") else { return }
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try (old + text + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private func saved(_ file: WordFile, _ text: Data) throws -> WordFile {
        let target = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).docx")
        var edits = WordEdits()
        edits.body = try WordFile.blocks(fromPage: text)
        try file.write(edits, to: target)
        return try WordFile(target)
    }

    @Test func appHasTheFilesOfTheEditor() {
        for name in ["index.html", "editor.js", "page.css", "lib/prosemirror-model.js"] {
            #expect(Bundle.main.url(forResource: "Editor/" + name, withExtension: nil) != nil, "\(name)")
        }
    }

    @Test func changesAFile() async throws {
        let file = try WordFile(Self.rich), stage = try Stage(), page = stage.page
        defer { stage.close() }
        page.pictures = { name in file.media(name).map { WordPictureData(data: $0.data, type: $0.type) } }
        _ = try await page.open(try file.page(), changed: nil)
        let untouched = try WordFile.blocks(fromPage: try await page.text())
        #expect(untouched.allSatisfy { if case .same = $0 { true } else { false } })
        try await stage.picture("word-flow")

        let found = try await page.find("Step two", WordFindOptions(matchesCase: true))
        #expect(found == WordFound(count: 1, current: 0))
        #expect(try await page.run(.toggle(.bold)))
        #expect(try await page.run(.color("C00000")))
        try await stage.wait("the buttons follow the text") {
            stage.selection?.isBold == true && stage.selection?.color == "C00000"
        }
        #expect(stage.selection?.list == .number)
        try await stage.type("Ädim iki – второй шаг – 둘째 단계")
        try await stage.wait("the app gets the text") {
            stage.events.contains { if case .text = $0 { true } else { false } }
        }
        #expect(try await page.plainText().contains("Ädim iki – второй шаг – 둘째 단계"))

        #expect(try await page.run(.table(rows: 2, columns: 3)))
        try await stage.wait("the cursor is in the table") { stage.selection?.table != nil }
        try await stage.type("Aşgabat")
        #expect(try await page.run(.addRowBelow))
        try await stage.picture("word-changed")

        let text = try await page.text()
        let again = try saved(file, text)
        let content = String(decoding: try again.page(), as: UTF8.self)
        #expect(content.contains("Ädim iki – второй шаг – 둘째 단계"))
        #expect(content.contains("Aşgabat"))
        // Everything else is what it was.
        let blocks = try WordFile.blocks(fromPage: text)
        #expect(blocks.count { if case .same = $0 { true } else { false } } == untouched.count - 1)
        let problems = stage.events.filter { if case .stopped = $0 { true } else { false } }
        #expect(problems.isEmpty)
    }

    @Test func showsThePageOfThePaper() async throws {
        let file = try WordFile(Self.rich), stage = try Stage(width: 744), page = stage.page
        defer { stage.close() }
        page.pictures = { name in file.media(name).map { WordPictureData(data: $0.data, type: $0.type) } }
        _ = try await page.open(try file.page(), changed: nil)
        try await page.setPaper(true)
        // The paper is 612 points wide, and 16 of the page are free on both sides.
        #expect(abs(page.view.pageZoom - 744 / (612 * 4 / 3 + 32)) < 0.01)
        let left = try await page.view.callAsyncJavaScript(
            "return document.querySelector('.ProseMirror').getBoundingClientRect().left", contentWorld: .page
        )
        // WebKit rounds to the points of the screen.
        #expect(abs((left as? Double ?? 0) - 16) < 0.1)
        try await stage.picture("word-paper")
        page.view.overrideUserInterfaceStyle = .dark
        try await stage.picture("word-paper-dark")
        let headings = try await page.headings()
        #expect(headings.map(\.text) == ["1-nji bölüm", "Глава 2. Пример текста", "제3장. 예시"])
        try await page.go(to: try #require(headings.last))
        try await stage.picture("word-paper-heading")
    }

    /// On an iPhone, the lines of tables were missing.
    @Test(arguments: [false, true]) func tablesHaveTheirLines(onPaper: Bool) async throws {
        let stage = try Stage(), page = stage.page
        defer { stage.close() }
        _ = try await page.open(try WordFile().page(), changed: nil)
        try await page.setPaper(onPaper)
        #expect(try await page.run(.table(rows: 3, columns: 3)))
        try await stage.picture("word-lines-\(onPaper ? "paper" : "flow")")
        #expect(try await Self.lines(in: page) == 4)
        // The file has its own lines.
        let file = try saved(WordFile(), try await page.text())
        _ = try await page.open(try file.page(), changed: nil)
        try await page.setPaper(onPaper)
        try await Task.sleep(for: .seconds(1))
        #expect(try await Self.lines(in: page) == 4)
    }

    /// How many dark lines go across a good part of the page.
    private static func lines(in page: WordPage) async throws -> Int {
        let image = try #require(try await page.view.takeSnapshot(configuration: nil).cgImage)
        let width = image.width, height = image.height
        var points = [UInt8](repeating: 255, count: width * height)
        let hasDrawn = points.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return context != nil
        }
        try #require(hasDrawn)
        var count = 0, wasLine = false
        for row in 0..<height {
            var longest = 0, length = 0
            for column in 0..<width {
                length = points[row * width + column] < 160 ? length + 1 : 0
                longest = max(longest, length)
            }
            let isLine = longest > width / 3
            if isLine, !wasLine { count += 1 }
            wasLine = isLine
        }
        return count
    }

    /// iOS ends the process of a page when it needs the memory.
    @Test func comesBackWhenItsProcessHasEnded() async throws {
        let file = try WordFile(Self.rich), stage = try Stage(), page = stage.page
        defer { stage.close() }
        let original = try file.page()
        _ = try await page.open(original, changed: nil)
        _ = try await page.find("Step two", WordFindOptions())
        _ = try await page.run(.toggle(.italic))
        let text = try await page.text()
        let end = NSSelectorFromString("_killWebContentProcess")
        try #require(page.view.responds(to: end))
        page.view.perform(end)
        try await stage.wait("the app hears about it") { stage.events.contains(.stopped(nil)) }
        _ = try await page.open(original, changed: text)
        #expect(try await page.text() == text)
    }

    @Test func staysFastWithALongText() async throws {
        let words = String(repeating: "Türkmenistan we Koreýa – соглашение о сотрудничестве – 협력에 관한 협정. ", count: 5)
        let blocks: [[String: Any]] = (1...3_000).map { number in
            ["type": "paragraph", "content": [["type": "text", "text": "\(number). \(words)"]]]
        }
        let clock = ContinuousClock()
        let file = try saved(WordFile(), try JSONSerialization.data(withJSONObject: ["blocks": blocks]))
        let stage = try Stage(), page = stage.page
        defer { stage.close() }
        let content = try file.page()
        let opening = try await clock.measure { _ = try await page.open(content, changed: nil) }
        let count = try await page.count()
        #expect(count.all.paragraphs == 3_000)
        _ = try await page.find("1500. ", WordFindOptions())
        try await stage.type("1500: ")
        let time = try await page.view.callAsyncJavaScript("""
            const start = performance.now();
            for (let number = 0; number < 20; number++) {
              document.execCommand("insertText", false, "a");
              await new Promise(requestAnimationFrame);
            }
            return (performance.now() - start) / 20;
            """, contentWorld: .page) as? Double
        let letter = try #require(time)
        var text = Data()
        let reading = try await clock.measure { text = try await page.text() }
        #expect(String(decoding: text, as: UTF8.self).contains("1500: aaaaaaaaaaaaaaaaaaaa"))
        try Self.note("""
            Long text: \(count.all.words) words, \(content.count / 1_000) KB for the page, opened in \(opening), \
            one letter \(letter) ms, read in \(reading)
            """)
        #expect(opening < .seconds(20))
        #expect(letter < 300)
        #expect(reading < .seconds(10))
    }
}
