import Foundation
import SlideCore

/// What the bars and the canvas do.
extension SlideModel {
    // MARK: Slides

    func goOn(by step: Int) async {
        guard slides.indices.contains(index + step) else { return }
        await show(slide: slides[index + step].id)
    }

    func addSlide(_ layout: Deck.Layout.ID? = nil) async {
        await endTyping()
        guard let layout = layout ?? deck?.usualLayout(after: slide) else { return }
        let place = index + 1
        item = nil
        await change("New slide", slide: { $0 }) { $0.addSlide(layout, at: place) }
    }

    func duplicate(slide id: Int) async {
        await endTyping()
        await change("Duplicate slide", slide: { $0 }) { try $0.duplicateSlide(id) }
    }

    func delete(slide id: Int) async {
        await endTyping()
        await change("Delete slide") { $0.deleteSlide(id) }
    }

    func move(slide id: Int, to place: Int) async {
        guard let old = deck?.index(of: id), old != place else { return }
        await change("Move slide") { $0.moveSlide(id, to: place) }
    }

    func toggleHidden(slide id: Int) async {
        guard let slide = slides.first(where: { $0.id == id }) else { return }
        let isHidden = !slide.isHidden
        await change(isHidden ? "Hide slide" : "Show slide") { $0.setHidden(isHidden, slide: id) }
    }

    // MARK: Things on a slide

    /// Where new things appear: in the middle, each one a little lower.
    private func place(width: Double, height: Double) -> SlideFrame {
        let size = deck?.size ?? Deck.usualSize, step = Double((scene?.items.count ?? 0) % 5) * 12
        return SlideFrame(
            x: (size.width - width) / 2 + step, y: (size.height - height) / 2 + step, width: width, height: height
        )
    }

    func add(_ kind: Deck.NewItem) async {
        await endTyping()
        let slide = slide, unit = (deck?.size.width ?? Deck.usualSize.width) / 960
        let frame = switch kind {
        case .text: place(width: 320 * unit, height: 36 * unit)
        case .shape: place(width: 200 * unit, height: 130 * unit)
        case .line: place(width: 240 * unit, height: 0)
        }
        let new = await change(kind.title) { $0.add(kind, frame: frame, to: slide) }
        item = new
        // A text field without a text cannot be seen.
        if kind == .text, let new { await beginTyping(.shape(new)) }
    }

    /// Photos never cover more than two thirds of the slide at first.
    func add(_ picture: PictureFile, explanation: String = "") async {
        await endTyping()
        let slide = slide, size = deck?.size ?? Deck.usualSize
        let scale = min(1, size.width * 0.66 / max(picture.width, 1), size.height * 0.66 / max(picture.height, 1))
        let frame = place(width: picture.width * scale, height: picture.height * scale)
        let new = await change("Add picture") {
            $0.addPicture(picture.data, picture.kind, explanation: explanation, frame: frame, to: slide)
        }
        item = new ?? nil
    }

    func setFrame(_ frame: SlideFrame, of item: Int) async {
        guard let old = scene?.item(item)?.frame, old != frame else { return }
        let slide = slide
        await change("Move") { $0.setFrame(frame, of: item, on: slide) }
    }

    /// With the keys of a keyboard.
    func nudge(_ x: Double, _ y: Double) async {
        guard let chosen else { return }
        let slide = slide, id = chosen.id, frame = chosen.frame.moved(by: CGSize(width: x, height: y))
        await change("Move", key: "nudge \(id)") { $0.setFrame(frame, of: id, on: slide) }
    }

    func deleteItem() async {
        guard let item, typing == nil else { return }
        let slide = slide
        self.item = nil
        await change("Delete") { $0.delete([item], on: slide) }
    }

    func duplicateItem() async {
        guard let item else { return }
        let slide = slide, new = await change("Duplicate") { $0.duplicate([item], on: slide) }
        if let first = new?.first { self.item = first }
    }

    func order(_ order: Deck.Order) async {
        guard let item else { return }
        let slide = slide
        await change("Order") { $0.move(item, order, on: slide) }
    }

    func ungroup() async {
        guard let item else { return }
        let slide = slide, parts = await change("Ungroup") { $0.ungroup(item, on: slide) }
        self.item = parts?.first
    }

    func explain(_ text: String) async {
        guard let item else { return }
        let slide = slide
        await change("Description") { $0.setExplanation(text, of: item, on: slide) }
    }

    // MARK: Looks

    func fill(_ paint: SlidePaint) async {
        guard let item else { return }
        let slide = slide
        await change("Fill") { $0.setFill(paint, of: item, on: slide) }
    }

    func line(_ paint: SlidePaint?, width: Double? = nil) async {
        guard let chosen else { return }
        let slide = slide, id = chosen.id
        // Without a line there is no width either.
        let width = width ?? (chosen.line == nil ? 1.5 : nil)
        await change("Line") { $0.setLine(paint, width: width, of: id, on: slide) }
    }

    func setAnchor(_ anchor: SlideText.Anchor) async {
        guard let item else { return }
        await endTyping()
        let slide = slide
        await change("Place of the text") { $0.setAnchor(anchor, of: item, on: slide) }
    }

    func setBackground(_ background: Deck.Background, isForAll: Bool) async {
        let slide = isForAll ? nil : slide
        await change("Background") { try $0.setBackground(background, of: slide) }
    }

    func setDesign(_ design: Deck.Design) async {
        await endTyping()
        await change("Theme") { try $0.setDesign(design) }
    }

    // MARK: Notes

    var notes: String {
        if let notesDraft, notesDraft.slide == slide { return notesDraft.text }
        return deck?.notes(of: slide) ?? ""
    }

    /// The speaker is writing. The words go into the presentation with `endNotes`, not with every letter.
    func writeNotes(_ text: String) {
        guard text != notes else { return }
        if let old = notesDraft, old.slide != slide { Task { await setNotes(old) } }
        notesDraft = SlideNotesDraft(slide: slide, text: text)
    }

    func endNotes() async {
        guard let draft = notesDraft else { return }
        await setNotes(draft)
        // More can be there already.
        if notesDraft == draft { notesDraft = nil }
    }

    private func setNotes(_ draft: SlideNotesDraft) async {
        await settle()
        // The slide can be gone.
        guard let deck, deck.index(of: draft.slide) != nil, deck.notes(of: draft.slide) != draft.text else { return }
        await change("Notes", key: "notes \(draft.slide)") { try $0.setNotes(draft.text, of: draft.slide) }
    }
}

extension Deck.NewItem {
    var title: String {
        switch self {
        case .text: "Add text"
        case .shape: "Add shape"
        case .line: "Add line"
        }
    }
}
