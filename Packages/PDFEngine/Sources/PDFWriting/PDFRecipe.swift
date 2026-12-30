import Foundation
import PDFCore

/// Translates everything that is different into the words that `cqpdf_change` understands.
struct PDFRecipe {
    /// A dictionary with these entries. Whatever counts, counts from 0.
    ///
    /// - `Date`: when the file was changed.
    /// - `Files`: the `Path`, the `Password` and the `Title` of every file from which pages are added.
    /// - `Title`: a name for the first file, when it is merged with others.
    /// - `Pages`: one dictionary for each page of the new file. It has the number of its `File` (0 is the first one)
    ///   and its old number as `Page`, or a size as `Blank`. More entries are a `Turn` (clockwise), a `Crop`, the
    ///   marks to `Drop`, the new and changed `Marks`, a `Layer` of invisible text, and a `Picture` that takes the
    ///   place of everything.
    /// - `Fields`: the `Objects` of a field and its `Value`.
    /// - `Places`: the `Object` of a place in the form, its `State` and its `Look`.
    /// - `Complete`: every field has a picture now.
    /// - `Flatten`: `Fields` or `All`.
    /// - `Clean`: title, author and the other details go.
    let value: PDFValue
    /// Every picture that the recipe names by its number.
    let looks: [PDFLook]

    /// - Parameter passwords: those of the added files, in the form that opens them.
    init(_ version: PDFVersion, contents: PDFContents, passwords: [PDFSourceID: String], date: PDFValue) {
        var pictures = Pictures()
        var entries: [String: PDFValue] = ["Date": date]
        let files = Self.files(of: version)
        if !files.isEmpty {
            entries["Files"] = .array(files.map { .dictionary([
                "Path": .bytes(version.files[$0]?.url.path ?? ""), "Password": .bytes(passwords[$0] ?? ""),
                "Title": .text(version.files[$0]?.title ?? ""),
            ]) })
        }
        if let title = version.title { entries["Title"] = .text(title) }
        entries["Pages"] = .array(version.changes.pages.map { page in
            let source = Self.source(of: page, files: files)
            return .dictionary(source.merging(Self.page(page, in: version, contents, date: date, &pictures)) { $1 })
        })
        let form = PDFFormRecipe(version, form: contents.form, needsLooks: contents.needsLooks, &pictures)
        entries.merge(form.entries) { $1 }
        switch version.flattening {
        case .nothing: break
        case .fields: entries["Flatten"] = .name("Fields")
        case .everything: entries["Flatten"] = .name("All")
        }
        if version.removesDetails { entries["Clean"] = .bool(true) }
        value = .dictionary(entries)
        looks = pictures.looks
    }

    /// The files that are really used, in the order of their first pages.
    private static func files(of version: PDFVersion) -> [PDFSourceID] {
        version.changes.pages.reduce(into: []) { files, page in
            if case .file(let id, _) = page.source, !files.contains(id) { files.append(id) }
        }
    }

    private static func source(of page: PDFPlacedPage, files: [PDFSourceID]) -> [String: PDFValue] {
        switch page.source {
        case .original(let number): ["Page": .integer(number)]
        case .file(let id, let number):
            ["File": .integer((files.firstIndex(of: id) ?? -1) + 1), "Page": .integer(number)]
        case .blank(let width, let height): ["Blank": .numbers([width, height])]
        }
    }

    private static func page(
        _ page: PDFPlacedPage, in version: PDFVersion, _ contents: PDFContents, date: PDFValue,
        _ pictures: inout Pictures
    ) -> [String: PDFValue] {
        var entries: [String: PDFValue] = [:]
        if case .original(let number) = page.source, contents.pages.indices.contains(number) {
            let area = contents.pages[number].area
            if let image = version.images[page.id] { entries["Picture"] = pictures.number(of: .image(image, area)) }
            if let words = version.words[page.id] { entries["Layer"] = pictures.number(of: .words(words, area)) }
        }
        if page.rotation != 0 { entries["Turn"] = .integer(page.rotation) }
        if let crop = page.crop { entries["Crop"] = crop.value }

        let marks = version.changes.marks.filter { $0.page == page.id } + unseen(on: page, version, contents)
        let changed = Set(marks.compactMap(\.origin))
        let dropped = version.changes.removed.filter { $0.page == page.id && !changed.contains($0) }.map(\.index)
        if !dropped.isEmpty { entries["Drop"] = .array(dropped.sorted().map(PDFValue.integer)) }
        let written = marks.compactMap { mark(from: $0, date: date, &pictures) }
        if !written.isEmpty { entries["Marks"] = .array(written) }
        return entries
    }

    /// Marks that every reader draws in its own way have to get a picture before they become a part of the page.
    private static func unseen(on page: PDFPlacedPage, _ version: PDFVersion, _ contents: PDFContents) -> [PDFMark] {
        guard version.flattening == .everything, version.images[page.id] == nil else { return [] }
        return contents.marks.filter { mark in
            mark.page == page.id && !mark.hasLook
                && mark.origin.map { !version.changes.removed.contains($0) } ?? true
        }
    }

    private static func mark(from mark: PDFMark, date: PDFValue, _ pictures: inout Pictures) -> PDFValue? {
        guard let new = mark.entries(date: date) else { return nil }
        var entries: [String: PDFValue] = ["With": .dictionary(new), "Look": pictures.number(of: .mark(mark))]
        if let origin = mark.origin {
            entries["Index"] = .integer(origin.index)
            entries["Without"] = .array(PDFMark.outdated.filter { new[$0] == nil }.map(PDFValue.name))
        }
        return .dictionary(entries)
    }

    /// The pictures of a recipe, each one only once.
    struct Pictures {
        private(set) var looks: [PDFLook] = []
        private var numbers: [PDFLook: Int] = [:]

        mutating func number(of look: PDFLook) -> PDFValue {
            if let number = numbers[look] { return .integer(number) }
            numbers[look] = looks.count
            looks.append(look)
            return .integer(looks.count - 1)
        }
    }
}

/// The part of the recipe for the fields of a form.
struct PDFFormRecipe {
    let entries: [String: PDFValue]

    init(_ version: PDFVersion, form: PDFForm, needsLooks: Bool, _ pictures: inout PDFRecipe.Pictures) {
        var fields: [PDFValue] = [], places: [PDFValue] = []
        // Without pictures of their own, all fields would be gone from the page.
        let isFlattened = version.flattening != .nothing
        for field in form.fields {
            let value = version.changes.values[field.name], shown = value ?? field.value
            if let value { fields.append(Self.field(field, value)) }
            for place in field.places {
                let isMissing = needsLooks || (isFlattened && !place.hasLook)
                guard value != nil || isMissing, let object = place.object else { continue }
                if let entry = Self.place(place, object, of: field, with: shown, isMissing, &pictures) {
                    places.append(entry)
                }
            }
        }
        var entries: [String: PDFValue] = [:]
        if !fields.isEmpty { entries["Fields"] = .array(fields) }
        if !places.isEmpty { entries["Places"] = .array(places) }
        if needsLooks { entries["Complete"] = .bool(true) }
        self.entries = entries
    }

    private static func field(_ field: PDFField, _ value: PDFFieldValue) -> PDFValue {
        var entries: [String: PDFValue] = ["Objects": .array(field.objects.map(\.value))]
        switch (field.kind, value) {
        case (.checkbox, _), (.radio, _): entries["Value"] = .name(value.text.isEmpty ? "Off" : value.text)
        case (.number, _):
            // Scripts of Acrobat calculate with it, so it is written without separators.
            let number = PDFNumberFormat.number(from: value.text)
            entries["Value"] = .text(number.map { PDFValue.number($0).syntax } ?? value.text)
        case (_, .choices(let choices)) where choices.count != 1:
            if !choices.isEmpty { entries["Value"] = .array(choices.map(PDFValue.text)) }
        default: entries["Value"] = .text(value.text)
        }
        return .dictionary(entries)
    }

    private static func place(
        _ place: PDFField.Place, _ object: PDFObjectID, of field: PDFField, with value: PDFFieldValue,
        _ isMissing: Bool, _ pictures: inout PDFRecipe.Pictures
    ) -> PDFValue? {
        guard let look = field.look(at: place, with: value) else { return nil }
        var entries: [String: PDFValue] = ["Object": object.value]
        guard case .button(let isOn, let isRound) = look.content, let choice = place.choice else {
            entries["Look"] = pictures.number(of: .field(look))
            return .dictionary(entries)
        }
        entries["State"] = .name(isOn ? choice : "Off")
        // The file has its own pictures of the button. They look the way the author wanted it.
        if isMissing || !place.hasLook {
            let states = [choice: true, "Off": false].mapValues { isOn in
                pictures.number(of: .field(PDFFieldLook(
                    content: .button(isOn: isOn, isRound: isRound), style: look.style, width: look.width,
                    height: look.height
                )))
            }
            entries["Look"] = .dictionary(states)
        }
        return .dictionary(entries)
    }
}

extension PDFObjectID {
    var value: PDFValue { .array([.integer(number), .integer(generation)]) }
}
