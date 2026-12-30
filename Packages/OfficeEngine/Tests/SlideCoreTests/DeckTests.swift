import Foundation
import OOXMLCore
import Testing
@testable import SlideCore

@Suite struct DeckTests {
    private static let picture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk"
        + "+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==") ?? Data()

    @Test func changesAreInTheFile() throws {
        var deck = Deck(.all[1])
        let first = deck.slides[0].id
        let title = try #require(deck.scene(of: first)?.items.first?.id)
        deck.setText(
            SlideTextEdit(paragraphs: [.init(runs: [.init(text: "Bitaraplyk – 중립 – нейтралитет", properties: nil)],
                                             properties: nil)]), at: .shape(title), on: first
        )
        var next = deck.addSlide(deck.layouts[1].id, at: 1)
        for (index, shape) in Deck.shapes.enumerated() {
            if index % 12 == 0, index > 0 { next = deck.addSlide(deck.layouts[5].id, at: deck.slides.count) }
            let place = SlideFrame(
                x: 70 + Double(index % 4) * 210, y: 150 + Double(index % 12 / 4) * 120, width: 160, height: 90
            )
            deck.add(.shape(shape), frame: place, to: next)
        }
        let corner = SlideFrame(x: 10, y: 10, width: 40, height: 40)
        let picture = deck.addPicture(Self.picture, "png", explanation: "A point", frame: corner, to: next)
        #expect(picture != nil)
        deck.add(.line(isArrow: true), frame: SlideFrame(x: 10, y: 60, width: 200, height: 20), to: next)
        try deck.setNotes("Birinji setir\nВторая строка", of: next)
        try deck.setBackground(.paint(.theme("accent2", light: 0.6)), of: next)
        try deck.setBackground(.paint(.theme("bg2", light: 0)), of: nil as Int?)
        try deck.setBackground(.paint(.rgb(0xFFF4E0)), of: next)
        let new = try TestDeck.reopened(deck, sample: "shapes")
        #expect(new.slides.count == 4)
        #expect(new.scene(of: first)?.title == "Bitaraplyk – 중립 – нейтралитет")
        #expect(new.notes(of: next) == "Birinji setir\nВторая строка")
        let scene = try #require(new.scene(of: next))
        #expect(scene.background == .color(SlideColor(0xFFF4E0)))
        let shown = scene.items.compactMap { if case .picture(let picture) = $0.content { picture } else { nil } }
        let part = try #require(shown.first?.part), data = try new.data(of: part)
        #expect(data == Self.picture)
    }

    @Test func slidesAreCopiedMovedAndDeleted() throws {
        var deck = Deck(.office)
        let first = deck.slides[0].id
        try deck.setNotes("Secret", of: first)
        let copied = try deck.duplicateSlide(first), copy = try #require(copied)
        #expect(deck.notes(of: copy) == "Secret")
        try deck.setNotes("Open", of: copy)
        #expect(deck.notes(of: first) == "Secret")
        let last = deck.addSlide(deck.layouts[6].id, at: 9)
        deck.moveSlide(last, to: 0)
        deck.setHidden(true, slide: copy)
        #expect(deck.slides.map(\.id) == [last, first, copy])
        deck.deleteSlide(first)
        let new = try TestDeck.reopened(deck, sample: "order")
        #expect(new.slides.map(\.id) == [last, copy] && new.slides.map(\.isHidden) == [false, true])
        // Nothing is left of a deleted slide.
        let words = try new.package.names.compactMap { try new.package.data(of: $0) }
            .map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!words.contains("Secret") && words.contains("Open"))
        deck.deleteSlide(last)
        deck.deleteSlide(copy)
        #expect(deck.slides.count == 1)
    }

    @Test func untouchedPartsStayAsTheyAre() throws {
        let old = try TestDeck.reopened(Deck(.office))
        var deck = old
        let id = deck.slides[0].id
        deck.add(.text, frame: SlideFrame(x: 0, y: 0, width: 100, height: 20), to: id)
        let new = try deck.saved()
        for part in old.package.names where part != old.slides[0].part {
            let (before, after) = (try old.package.data(of: part), try new.package.data(of: part))
            #expect(before == after, "\(part)")
        }
    }

    @Test func sectionsKeepTheirSlides() throws {
        var deck = Deck(.office)
        let first = deck.slides[0].id, second = deck.addSlide(deck.layouts[1].id, at: 1)
        let list = """
            <p:extLst xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\
            <p:ext uri="{521415D9-36F7-43E2-AB2F-B90AF26B5E84}"><p14:sectionLst \
            xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main"><p14:section name="A" \
            id="{6F1C2D3E-0001-4000-8000-000000000001}"><p14:sldIdLst><p14:sldId id="\(first)"/></p14:sldIdLst>\
            </p14:section><p14:section name="B" id="{6F1C2D3E-0001-4000-8000-000000000002}"><p14:sldIdLst>\
            <p14:sldId id="\(second)"/></p14:sldIdLst></p14:section></p14:sectionLst></p:ext></p:extLst>
            """
        deck.presentation = deck.presentation.setting(try XMLElement(Data(list.utf8)), order: SlideOrder.parts)
        func sections(_ deck: Deck) -> [[String]] {
            deck.presentation.descendants("p14:sldIdLst").map { $0.elements.compactMap { $0["id"] } }
        }
        let third = deck.addSlide(deck.layouts[1].id, at: 1)
        #expect(sections(deck) == [["\(first)", "\(third)"], ["\(second)"]])
        deck.moveSlide(third, to: 2)
        #expect(sections(deck) == [["\(first)"], ["\(second)", "\(third)"]])
        deck.moveSlide(second, to: 0)
        #expect(sections(deck) == [["\(second)", "\(first)"], ["\(third)"]])
        deck.deleteSlide(first)
        #expect(sections(deck) == [["\(second)"], ["\(third)"]])
        _ = try TestDeck.reopened(deck, sample: "sections")
    }

    @Test func deletedShapesTakeTheirAnimationsAlong() throws {
        func effect(_ shape: Int, _ id: Int) -> String {
            """
            <p:par><p:cTn id="\(id)" fill="hold"><p:stCondLst><p:cond delay="indefinite"/></p:stCondLst><p:childTnLst>\
            <p:par><p:cTn id="\(id + 1)" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst>\
            <p:par><p:cTn id="\(id + 2)" presetID="1" presetClass="entr" presetSubtype="0" fill="hold" grpId="0" \
            nodeType="clickEffect"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst><p:set><p:cBhvr>\
            <p:cTn id="\(id + 3)" dur="1" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst></p:cTn><p:tgtEl>\
            <p:spTgt spid="\(shape)"/></p:tgtEl><p:attrNameLst><p:attrName>style.visibility</p:attrName>\
            </p:attrNameLst>\
            </p:cBhvr><p:to><p:strVal val="visible"/></p:to></p:set></p:childTnLst></p:cTn></p:par></p:childTnLst>\
            </p:cTn></p:par></p:childTnLst></p:cTn></p:par>
            """
        }
        let timing = """
            <p:timing><p:tnLst><p:par><p:cTn id="1" dur="indefinite" restart="never" nodeType="tmRoot"><p:childTnLst>\
            <p:seq concurrent="1" nextAc="seek"><p:cTn id="2" dur="indefinite" nodeType="mainSeq"><p:childTnLst>\
            \(effect(5, 3))\(effect(6, 7))</p:childTnLst></p:cTn><p:prevCondLst><p:cond evt="onPrev" delay="0">\
            <p:tgtEl>\
            <p:sldTgt/></p:tgtEl></p:cond></p:prevCondLst><p:nextCondLst><p:cond evt="onNext" delay="0"><p:tgtEl>\
            <p:sldTgt/></p:tgtEl></p:cond></p:nextCondLst></p:seq></p:childTnLst></p:cTn></p:par></p:tnLst><p:bldLst>\
            <p:bldP spid="5" grpId="0" animBg="1"/><p:bldP spid="6" grpId="0" animBg="1"/></p:bldLst></p:timing>
            """
        let look = "<a:solidFill><a:srgbClr val=\"336699\"/></a:solidFill>"
        let shapes = TestDeck.shape(5, 50, 50, 100, 100, look: look) + TestDeck.shape(6, 200, 50, 100, 100, look: look)
        var deck = try TestDeck.deck(shapes, timing: timing)
        _ = try TestDeck.reopened(deck, sample: "animated")
        let slide = deck.slides[0].id
        deck.delete([5], on: slide)
        let left = try #require(deck.slides[0].xml.first("p:timing"))
        #expect(left.descendants("p:spTgt").compactMap { $0["spid"] } == ["6"])
        #expect(left.first("p:bldLst")?.elements.count == 1)
        #expect(left.descendants("p:childTnLst").allSatisfy { !$0.elements.isEmpty })
        _ = try TestDeck.reopened(deck, sample: "animated-less")
        deck.delete([6], on: slide)
        #expect(deck.slides[0].xml.first("p:timing") == nil)
    }

    @Test func shapesAreMovedCopiedAndUngrouped() throws {
        let group = """
            <p:grpSp><p:nvGrpSpPr><p:cNvPr id="10" name="Group"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr>\
            <a:xfrm rot="2700000"><a:off x="1270000" y="1270000"/><a:ext cx="2540000" cy="1270000"/>\
            <a:chOff x="0" y="0"/>\
            <a:chExt cx="1270000" cy="635000"/></a:xfrm><a:solidFill><a:srgbClr val="AA0000"/></a:solidFill>\
            </p:grpSpPr>\
            \(TestDeck.shape(11, 0, 0, 50, 25, look: "<a:grpFill/>"))\(TestDeck.shape(12, 50, 25, 50, 25))</p:grpSp>
            """
        var deck = try TestDeck.deck(TestDeck.shape(5, 0, 0, 40, 40) + group)
        let slide = deck.slides[0].id
        let copies = deck.duplicate([5, 10], on: slide)
        let tree = try #require(deck.slides[0].xml.at("p:cSld", "p:spTree")), numbers = ShapeTree.numbers(in: tree)
        #expect(copies.count == 2 && numbers.count == 9 && Set(numbers).count == 9)
        deck.move(5, .front, on: slide)
        #expect(deck.scene(of: slide)?.items.last?.id == 5)
        deck.move(5, .backward, on: slide)
        #expect(deck.scene(of: slide)?.items.map(\.id) == [10, copies[0], 5, copies[1]])
        let before = try #require(deck.scene(of: slide)?.item(11))
        #expect(deck.ungroup(10, on: slide) == [11, 12])
        let after = try #require(deck.scene(of: slide)?.item(11))
        #expect(abs(before.frame.x - after.frame.x) < 0.01 && abs(before.frame.width - after.frame.width) < 0.01)
        #expect(after.frame.rotation == 45 && after.fill == .color(SlideColor(0xAA0000)))
        _ = try TestDeck.reopened(deck, sample: "groups")
    }

    @Test func textKeepsWhatTheAppDoesNotKnow() throws {
        let text = "<a:p><a:pPr rtl=\"0\" fontAlgn=\"base\"/><a:r><a:rPr lang=\"tk-TM\" kern=\"1200\" dirty=\"0\"/>"
            + "<a:t>Salam</a:t></a:r></a:p>"
        var deck = try TestDeck.deck(TestDeck.shape(5, 0, 0, 100, 100, text: text))
        let slide = deck.slides[0].id
        var runs = SlideRunChange(), paragraphs = SlideParagraphChange()
        (runs.isBold, runs.color, runs.font, runs.size) = (true, .theme("accent1", light: -0.25), "Georgia", 20)
        (paragraphs.alignment, paragraphs.list) = (.center, .numbers)
        deck.change(.shape(5), on: slide, runs: runs, paragraphs: paragraphs)
        let edit = try #require(deck.text(at: .shape(5), on: slide))
        #expect(edit.paragraphs[0].runs[0].properties?["kern"] == "1200")
        #expect(edit.paragraphs[0].properties?["rtl"] == "0")
        let shown = try #require(deck.shownText(at: .shape(5), on: slide)?.paragraphs.first)
        #expect(shown.runs[0].look.isBold && shown.runs[0].look.font == "Georgia" && shown.runs[0].look.size == 20)
        #expect(shown.alignment == .center && shown.bullet?.text == "1.")
        deck.setFill(.rgb(0x00AA55), of: 5, on: slide)
        deck.setLine(.theme("tx1", light: 0), width: 3, of: 5, on: slide)
        deck.setExplanation("Greeting", of: 5, on: slide)
        deck.setAnchor(.bottom, of: 5, on: slide)
        let item = try #require(try TestDeck.reopened(deck, sample: "text").scene(of: slide)?.item(5))
        #expect(item.fill == .color(SlideColor(0x00AA55)) && item.line?.width == 3 && item.explanation == "Greeting")
        #expect(item.text?.anchor == .bottom)
    }

    @Test func themesChangeAllSlides() throws {
        var deck = Deck(.office)
        let slide = deck.slides[0].id
        let id = deck.add(.shape("rect"), frame: SlideFrame(x: 0, y: 0, width: 50, height: 50), to: slide)
        try deck.setDesign(.all[2])
        #expect(deck.design(of: slide) == .all[2])
        #expect(deck.scene(of: slide)?.item(id)?.fill == .color(SlideColor(0x3B5BDB)))
        #expect(deck.scene(of: slide)?.items.first?.text?.paragraphs.first?.endLook.font == "Trebuchet MS")
        _ = try TestDeck.reopened(deck, sample: "design")
    }

    @Test func changesAreTakenBack() async throws {
        let engine = DeckEngine(Deck(.office)), layout = await engine.state.deck.layouts[1].id
        let (state, slide) = try await engine.change("Add slide") { $0.addSlide(layout, at: 1) }
        #expect(state.undoTitle == "Add slide" && state.deck.slides.count == 2)
        for share in 1...3 {
            try await engine.change("Background", key: "background") {
                try $0.setBackground(.paint(.rgb(UInt32(share))), of: slide)
            }
        }
        let back = await engine.undo()
        #expect(back.deck.scene(of: slide)?.background == .color(.white) && back.redoTitle == "Background")
        #expect(await engine.undo().deck.slides.count == 1)
        _ = await engine.redo()
        #expect(await engine.redo().deck.scene(of: slide)?.background == .color(SlideColor(3)))
    }

    @Test func otherFilesAreRefused() {
        var package = OfficePackage()
        let part = PartName("/word/document.xml")
        var links = Relationships(of: nil)
        _ = links.add("officeDocument", to: part)
        package.set(links, of: nil)
        package.set(XMLElement("w:document"), for: part, type: "application/wordprocessingml.document.main+xml")
        let wrong = package
        #expect(throws: OfficeError.otherFormat) { try Deck(wrong) }
    }
}
