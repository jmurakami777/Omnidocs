import Foundation
import OOXMLCore
import Testing
@testable import SlideCore

/// PowerPoint has saved this file in its strict format, with other names and with "50%" instead of 50000.
@Suite struct StrictDeckTests {
    @Test func readsAndKeepsTheFormat() throws {
        let url = try #require(Bundle.module.url(forResource: "Files/strict", withExtension: "pptx"))
        var deck = try Deck(url)
        let slide = try #require(deck.slides.first?.id), scene = try #require(deck.scene(of: slide))
        #expect(!scene.items.isEmpty && deck.slides.count > 1)
        let shape = deck.add(.shape("star5"), frame: SlideFrame(x: 40, y: 40, width: 90, height: 90), to: slide)
        try deck.setNotes("Bellik – заметка – 메모", of: slide)
        let again = try TestDeck.reopened(deck, sample: "strict")
        #expect(again.slides.count == deck.slides.count && again.notes(of: slide) == "Bellik – заметка – 메모")
        #expect(again.scene(of: slide)?.items.contains { $0.id == shape } == true)
        #expect(again.slides[0].xml["xmlns:p"] == "http://purl.oclc.org/ooxml/presentationml/main")
    }

    @Test(arguments: [("50%", 0.5), ("50000", 0.5), ("-25%", -0.25)]) func readsPercents(text: String, share: Double) {
        #expect(Percent.read(text) == share)
    }
}
