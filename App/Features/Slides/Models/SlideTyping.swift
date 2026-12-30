import Foundation
import OOXMLCore
import SlideCore

/// Writing on a slide. The text goes into the deck when somebody stops writing.
extension SlideModel {
    func beginTyping(_ place: Deck.TextPlace) async {
        if typing?.place == place, typing?.slide == slide { return }
        await endTyping()
        let slide = slide
        guard let deck, var text = deck.text(at: place, on: slide) else { return }
        if text.paragraphs.isEmpty { text.paragraphs = [.init(runs: [], properties: nil)] }
        // The user can have gone on to another slide.
        guard let shown = await Self.shown(deck, text, place, slide), slide == self.slide else { return }
        item = place.item
        let end = text.flat.utf16.count
        typing = SlideTyping(slide: slide, place: place, text: text, shown: shown, selection: end..<end)
    }

    private nonisolated static func shown(
        _ deck: Deck, _ text: SlideTextEdit, _ place: Deck.TextPlace, _ slide: Int
    ) async -> SlideText? {
        deck.shown(text, at: place, on: slide)
    }

    /// The keyboard has changed the text. Signs of lists and their numbers follow a moment later.
    func typed(_ text: SlideTextEdit, selection: Range<Int>) {
        guard var typing, let deck else { return }
        guard typing.text != text else {
            if typing.selection != selection {
                self.typing?.selection = selection
                self.typing?.next = nil
            }
            return
        }
        // The new letter has got the look that was waiting.
        (typing.text, typing.selection, typing.next) = (text, selection, nil)
        self.typing = typing
        let place = typing.place, slide = typing.slide
        Task {
            let shown = await Self.shown(deck, text, place, slide)
            // The next letter can be there already.
            if let shown, self.typing?.text == text { self.typing?.shown = shown }
        }
    }

    /// - Parameter stays: the text goes into the file, and the keyboard stays open.
    func endTyping(stays: Bool = false) async {
        guard let typing, let deck else { return }
        if !stays { self.typing = nil }
        let slide = typing.slide, place = typing.place, text = typing.text, measure = tools.measure
        guard let old = deck.text(at: place, on: slide), old.joined != text.joined else { return }
        await change("Typing", key: stays ? "typing \(place)" : nil) { deck in
            deck.setText(text, at: place, on: slide)
            Self.fit(&deck, place, slide, measure)
        }
    }

    /// Letters become smaller, or the shape grows, as its author wanted it.
    private nonisolated static func fit(
        _ deck: inout Deck, _ place: Deck.TextPlace, _ slide: Int, _ measure: SlideMeasure
    ) {
        guard case .shape(let id) = place, let item = deck.scene(of: slide)?.item(id), var text = item.text else {
            return
        }
        switch text.fit {
        case .none: return
        case .smaller:
            text.fit = .smaller(scale: 1, lines: 1)
            deck.setFit(scale: measure.fit(text, item.textBox.size), of: id, on: slide)
        case .grows:
            guard item.textBox.height > 0, text.direction == .normal else { return }
            let height = measure.height(text, item.textBox.size)
            var frame = item.frame
            // The text can have less room than the shape.
            frame.height += height - item.textBox.height
            guard abs(frame.height - item.frame.height) > 0.5, frame.height > 1 else { return }
            // It grows to the side away from its fixed edge.
            if text.anchor == .middle { frame.y -= (frame.height - item.frame.height) / 2 }
            if text.anchor == .bottom { frame.y -= frame.height - item.frame.height }
            deck.setFrame(frame, of: id, on: slide)
        }
    }

    // MARK: Look of the letters

    /// Of the letters that somebody writes or has chosen, for the buttons.
    var letters: SlideRunLook? {
        if let typing {
            let place = typing.selection.isEmpty ? typing.selection.lowerBound : typing.selection.lowerBound + 1
            guard var look = typing.shown.look(at: place)?.run else { return nil }
            if let next = typing.next { Self.read(next, into: &look) }
            return look
        }
        let first = chosen?.text?.paragraphs.first
        return first?.runs.first?.look ?? first?.endLook
    }

    var paragraph: SlideParagraph? {
        if let typing { return typing.shown.look(at: typing.selection.lowerBound)?.paragraph }
        return chosen?.text?.paragraphs.first
    }

    /// The buttons show at once what the next letter will be like.
    private static func read(_ xml: XMLElement, into look: inout SlideRunLook) {
        look.isBold = xml["b"].map { $0 == "1" } ?? look.isBold
        look.isItalic = xml["i"].map { $0 == "1" } ?? look.isItalic
        look.isUnderlined = xml["u"].map { $0 != "none" } ?? look.isUnderlined
        look.isStruck = xml["strike"].map { $0 != "noStrike" } ?? look.isStruck
        look.size = xml.decimal("sz").map { min(max($0 / 100, 1), 4_000) } ?? look.size
        look.font = xml.first("a:latin")?["typeface"] ?? look.font
    }

    func format(_ change: SlideRunChange) async {
        guard let typing else { return await formatAll(change, nil) }
        if typing.selection.isEmpty {
            let place = typing.selection.lowerBound
            let known = typing.next ?? typing.text.properties(at: place)
            self.typing?.next = change.applied(to: known)
            self.typing?.revision += 1
        } else {
            await replace(typing.text.changing(typing.selection, change))
        }
    }

    func format(_ change: SlideParagraphChange) async {
        guard let typing else { return await formatAll(nil, change) }
        await replace(typing.text.changing(typing.selection, change))
    }

    private func replace(_ text: SlideTextEdit) async {
        guard let typing, let deck, let shown = await Self.shown(deck, text, typing.place, typing.slide),
            // Something was typed in the meantime.
            self.typing?.text == typing.text else { return }
        self.typing?.text = text
        self.typing?.shown = shown
        self.typing?.revision += 1
    }

    private func formatAll(_ runs: SlideRunChange?, _ paragraphs: SlideParagraphChange?) async {
        guard let chosen, chosen.takesText else { return }
        let slide = slide, id = chosen.id, measure = tools.measure
        await change("Format") { deck in
            deck.change(.shape(id), on: slide, runs: runs, paragraphs: paragraphs)
            Self.fit(&deck, .shape(id), slide, measure)
        }
    }
}

extension SlideTextEdit {
    /// What the file says about the letter in front of a place.
    func properties(at place: Int) -> XMLElement? {
        var start = 0
        for paragraph in paragraphs {
            for run in paragraph.runs {
                let end = start + (run.kind == .line ? 1 : run.text.utf16.count)
                if place <= end { return run.properties }
                start = end
            }
            if place <= start { return paragraph.runs.last?.properties ?? paragraph.end }
            start += 1
        }
        return paragraphs.last?.end
    }
}
