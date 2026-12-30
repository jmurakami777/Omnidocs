import Foundation
import PDFCore

/// Compares a finished file with what it should contain, so that a mistake of OmniDocs never takes the place of
/// the user's file.
struct PDFProof {
    let version: PDFVersion
    let contents: PDFContents

    init(_ version: PDFVersion, contents: PDFContents) {
        self.version = version
        self.contents = contents
    }

    func accepts(_ new: PDFContents) -> Bool {
        hasPages(new) && hasMarks(new) && hasValues(new)
    }

    private func hasPages(_ new: PDFContents) -> Bool {
        guard new.pages.count == version.changes.pages.count else { return false }
        return zip(version.changes.pages, new.pages).allSatisfy { page, new in
            guard case .original(let number) = page.source, contents.pages.indices.contains(number) else { return true }
            let old = contents.pages[number], area = page.crop?.intersection(with: old.area) ?? old.area
            return new.turn == (old.turn + page.rotation) % 360 && new.area.isNearly(area)
        }
    }

    private func hasMarks(_ new: PDFContents) -> Bool {
        // Whatever has no picture cannot become a part of the page.
        guard version.flattening != .everything else { return true }
        let found = Dictionary(grouping: new.marks, by: \.page.value).mapValues(\.count)
        return version.changes.pages.enumerated().allSatisfy { index, page in
            guard case .original = page.source else { return true }
            let old = contents.marks.filter { mark in
                mark.page == page.id && version.images[page.id] == nil
                    && mark.origin.map { !version.changes.removed.contains($0) } ?? true
            }
            let changed = version.changes.marks.filter { $0.page == page.id && $0.hasColor }
            // The picture of a signature that is no longer valid stays as a mark.
            let signatures = contents.isSigned ? places(of: .signature, on: page.id).count : 0
            let expected = old.count + changed.count
            return (expected...expected + signatures).contains(found[index, default: 0])
        }
    }

    private func places(of kind: PDFField.Kind, on page: PDFPageID) -> [PDFField.Place] {
        contents.form.fields.filter { $0.kind == kind }.flatMap(\.places).filter { $0.page == page.value }
    }

    private func hasValues(_ new: PDFContents) -> Bool {
        guard version.flattening == .nothing else { return new.form.fields.isEmpty }
        return version.changes.values.allSatisfy { name, value in
            if isGone(name) { return true }
            guard let field = new.form.fields.first(where: { $0.name == name }) else { return false }
            if case .number = field.kind, let number = PDFNumberFormat.number(from: value.text) {
                return PDFNumberFormat.number(from: field.value.text).map { abs($0 - number) < 0.001 } ?? false
            }
            // An answer that is not in the list is typed, but it is still a choice in the file.
            if case .list = field.kind, case .text(let text) = value { return field.value.text == text }
            return value.isEmpty ? field.value.isEmpty : field.value == value
        }
    }

    /// Whether a field stood only on pages that the new file does not have.
    private func isGone(_ name: String) -> Bool {
        let kept = Set(version.changes.pages.filter { version.images[$0.id] == nil }.compactMap { page in
            if case .original(let number) = page.source { number } else { nil }
        })
        let places = contents.form.fields.filter { $0.name == name }.flatMap(\.places)
        return !places.isEmpty && !places.contains { kept.contains($0.page) }
    }
}

extension PDFArea {
    fileprivate func isNearly(_ other: PDFArea) -> Bool {
        let differences = [x - other.x, y - other.y, right - other.right, top - other.top]
        return differences.allSatisfy { abs($0) < 0.01 }
    }
}
