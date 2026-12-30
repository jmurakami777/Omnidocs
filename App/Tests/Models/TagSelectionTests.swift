@testable import OmniDocs
import StorageCore
import Testing

struct TagSelectionTests {
    private let red = StorageCore.Tag(id: 1, name: "Möhüm", color: .red)
    private let blue = StorageCore.Tag(id: 2, name: "Проект", color: .blue)

    private func item(_ tags: [StorageCore.Tag]) -> FileItem {
        FileItem(path: FilePath(.workspace, ["a.txt"]), kind: .text, marks: FileMarks(tags: tags))
    }

    @Test func tellsAllFromSome() {
        var selection = TagSelection([item([red, blue]), item([red])])
        #expect(selection.state(of: red) == .all)
        #expect(selection.state(of: blue) == .some)
        #expect(TagSelection([]).state(of: red) == .none)

        let hasBlue = selection.toggle(blue), hasRed = selection.toggle(red)
        #expect(hasBlue && !hasRed)
        #expect(selection.state(of: blue) == .all)
        #expect(selection.state(of: red) == .none)
    }
}
