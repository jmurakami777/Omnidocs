#if DEBUG
import Foundation
import SlideCore

/// An invented presentation for the UI tests: titles, a list, shapes, a picture, notes and a hidden slide.
enum DemoSlides {
    static func write(to url: URL, picture: Data) throws {
        var deck = Deck(Deck.Design.office)
        guard let first = deck.slides.first?.id, let usual = deck.usualLayout(after: first) else { return }
        write(["Meselename", "Повестка дня · 의제"], to: first, of: &deck)

        let list = deck.addSlide(usual, at: 1)
        write(["Çykyşlar", "Açylyş\nОбзор проектов\n예산 검토\nNetijeler"], to: list, of: &deck)
        try deck.setNotes("Welcome the guests first.\nСначала приветствие. 먼저 인사.", of: list)

        let shapes = deck.addSlide(usual, at: 2)
        write(["Türkmenistan · 서울"], to: shapes, of: &deck)
        // The empty field would lie over the shapes.
        if let field = deck.scene(of: shapes)?.items.last?.id { deck.delete([field], on: shapes) }
        let box = deck.add(.shape("roundRect"), frame: frame(80, 190, 220, 120), to: shapes)
        deck.setText(text("Açylyş"), at: .shape(box), on: shapes)
        deck.add(.line(isArrow: true), frame: frame(310, 250, 110, 0), to: shapes)
        let star = deck.add(.shape("star5"), frame: frame(440, 180, 140, 140), to: shapes)
        deck.setFill(.theme("accent4", light: 0), of: star, on: shapes)
        deck.addPicture(picture, "png", explanation: "Invented picture", frame: frame(640, 190, 200, 130), to: shapes)

        let hidden = deck.addSlide(usual, at: 3)
        write(["Приложение", "Only for questions"], to: hidden, of: &deck)
        deck.setHidden(true, slide: hidden)
        try deck.write(to: url)
    }

    private static func frame(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> SlideFrame {
        SlideFrame(x: x, y: y, width: width, height: height)
    }

    /// One text for each field, from the title on.
    private static func write(_ texts: [String], to slide: Int, of deck: inout Deck) {
        let fields = deck.scene(of: slide)?.items ?? []
        for (field, words) in zip(fields, texts) { deck.setText(text(words), at: .shape(field.id), on: slide) }
    }

    private static func text(_ words: String) -> SlideTextEdit {
        SlideTextEdit(paragraphs: words.split(separator: "\n").map { line in
            .init(runs: [.init(text: String(line), properties: nil)], properties: nil)
        })
    }
}
#endif
