import Foundation
import Observation
import OOXMLCore
import SlideCore
import StorageCore

/// How much room texts need with the fonts of this device.
struct SlideMeasure: Sendable {
    /// The height that a shape with this size needs for its text and the space around it.
    let height: @Sendable (SlideText, CGSize) -> Double
    /// How much smaller the letters have to be. 1 when everything has room.
    let fit: @Sendable (SlideText, CGSize) -> Double
}

/// Turns slides into the pages of a PDF file, exactly as they are on the screen.
typealias SlidePrinting = @Sendable (Deck, String, URL, ProgressHandler) async throws -> Void

/// What the app needs for slides and what only Apple's systems can do.
struct SlideTools: Sendable {
    let measure: SlideMeasure
    let printPDF: SlidePrinting
}

/// What somebody is writing at the moment.
struct SlideTyping: Equatable {
    let slide: Int
    let place: Deck.TextPlace
    var text: SlideTextEdit
    /// With the look of each letter.
    var shown: SlideText
    var selection = 0..<0
    /// For the next letter, when nothing is chosen.
    var next: XMLElement?
    /// Goes up when a button has changed the text, and not the keyboard.
    var revision = 0
}

/// What the speaker has written, on its way into the presentation.
struct SlideNotesDraft: Equatable {
    let slide: Int
    let text: String
}

/// A PowerPoint file on the screen.
@MainActor
@Observable
final class SlideModel {
    enum Phase: Equatable {
        case opening, ready
        case failed(String)
    }

    let file: DocumentFile
    @ObservationIgnored let tools: SlideTools
    private(set) var phase = Phase.opening
    private(set) var state: DeckEngine.State?
    /// The slide in the middle of the screen.
    private(set) var slide = 0
    /// Everything on it.
    private(set) var scene: SlideScene?
    /// The shape with handles.
    var item: SlideItem.ID?
    var typing: SlideTyping?
    var notesDraft: SlideNotesDraft?

    @ObservationIgnored private var engine: DeckEngine?
    /// The deck reads from it, so it has to stay.
    @ObservationIgnored private(set) var copy: TemporaryCopy?
    /// Changes come one after the other, in the order in which the user has made them.
    @ObservationIgnored private var last: Task<Void, Never>?

    init(file: DocumentFile, tools: SlideTools) {
        self.file = file
        self.tools = tools
        file.source = self
    }

    // MARK: Opening

    func open() async {
        guard engine == nil else { return }
        phase = .opening
        do {
            let copy = try await file.makeCopy(), url = try copy.file()
            let engine = try await file.jobs.run("Opening \"\(file.name)\"") { _ in
                defer { withExtendedLifetime(copy) {} }
                return DeckEngine(try Deck(url))
            }
            let state = await engine.state
            guard let first = state.deck.slides.first else { throw SlideProblem.empty }
            (self.engine, self.copy) = (engine, copy)
            await show(state, slide: first.id)
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: What is shown

    var deck: Deck? { state?.deck }
    var slides: [Deck.Slide] { deck?.slides ?? [] }
    var index: Int { deck?.index(of: slide) ?? 0 }
    var chosen: SlideItem? { item.flatMap { scene?.item($0) } }

    func show(slide id: Int) async {
        guard let state, id != slide, state.deck.index(of: id) != nil else { return }
        await endTyping()
        await endNotes()
        await show(self.state ?? state, slide: id)
    }

    private func show(_ new: DeckEngine.State, slide id: Int) async {
        let scene = await Self.scene(new.deck, id)
        // A newer one can have been faster.
        if let state, state.version > new.version { return }
        // Another slide can have something with the same number.
        if id != slide { item = nil }
        (state, slide, self.scene) = (new, id, scene)
        if let item, scene?.item(item) == nil { self.item = nil }
    }

    nonisolated static func scene(_ deck: Deck, _ slide: Int) async -> SlideScene? {
        deck.scene(of: slide, today: .now)
    }

    // MARK: Changing

    /// Everything that changes the deck goes through here. When it does not work, the user gets to know why.
    /// - Parameters:
    ///   - key: small changes with the same key are taken back together.
    ///   - slide: the one to show afterwards. Nil: the same.
    @discardableResult
    func change<Answer: Sendable>(
        _ title: String, key: String? = nil, slide: (@Sendable (Answer) -> Int?)? = nil,
        _ edit: @escaping @Sendable (inout Deck) throws -> Answer
    ) async -> Answer? {
        await inTurn { engine in
            let (state, answer) = try await engine.change(title, key: key, edit)
            let wanted = slide?(answer) ?? self.slide
            await self.show(state, slide: self.known(wanted, in: state.deck))
            self.file.noteChange()
            return answer
        }
    }

    /// A deleted slide cannot be shown. Then the one in its place is.
    private func known(_ id: Int, in deck: Deck) -> Int {
        if deck.index(of: id) != nil { return id }
        return deck.slides[min(index, deck.slides.count - 1)].id
    }

    @discardableResult
    private func inTurn<Answer: Sendable>(
        _ work: @escaping @MainActor (DeckEngine) async throws -> Answer
    ) async -> Answer? {
        guard let engine else { return nil }
        let before = last
        let task = Task {
            await before?.value
            return await file.attempt { try await work(engine) }
        }
        last = Task { _ = await task.value }
        return await task.value
    }

    /// Waits until every change is in the deck.
    func settle() async { await last?.value }

    func undo() async { await step { await $0.undo() } }
    func redo() async { await step { await $0.redo() } }

    private func step(_ go: @escaping @Sendable (DeckEngine) async -> DeckEngine.State) async {
        await endTyping()
        await endNotes()
        await inTurn { engine in
            let state = await go(engine)
            await self.show(state, slide: self.known(self.slide, in: state.deck))
            self.file.noteChange()
        }
    }
}

// MARK: Saving

extension SlideModel: DocumentSource {
    func catchUp() async {
        await endTyping(stays: true)
        await endNotes()
        await settle()
    }

    func writer() -> DocumentFile.Writer? {
        guard let deck, let copy else { return nil }
        return { target in
            // Everything that is unchanged comes from there.
            defer { withExtendedLifetime(copy) {} }
            try deck.write(to: target)
        }
    }

    /// All slides that are not hidden, as a new file next to this one.
    func exportPDF() async {
        await catchUp()
        guard let deck, let copy else { return }
        let name = file.name, stem = FileName.split(name).stem, library = file.library, folder = file.folder
        let print = tools.printPDF
        await file.attempt {
            let paths = try await file.jobs.run("Exporting \"\(name)\"") { progress in
                defer { withExtendedLifetime(copy) {} }
                return try await library.create(in: folder) { folder in
                    let target = folder.appendingPathComponent("\(stem).pdf")
                    try await print(deck, stem, target, progress)
                    return [target]
                }
            }
            if let path = paths.first { file.say("\"\(path.name)\" is ready, next to this file.") }
        }
    }
}

enum SlideProblem: LocalizedError {
    case empty

    var errorDescription: String? { "This presentation has no slides." }
}
