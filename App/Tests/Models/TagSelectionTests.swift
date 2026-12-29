@testable import OmniDocs
import StorageCore
import Testing

struct TagSelectionTests {
    private let red = Tag(id: 1, name: "Möhüm", color: .red)
    private let blue = Tag(id: 2, name: "Проект", color: .blue)

    private func item(_ tags: [Tag]) -> FileItem {
        FileItem(path: FilePath(.workspace, ["a.txt"]), kind: .text, marks: FileMarks(tags: tags))
    }

    @Test func tellsAllFromSome() {
        var selection = TagSelection([item([red, blue]), item([red])])
        #expect(selection.state(of: red) == .all)
        #expect(selection.state(of: blue) == .some)
        #expect(TagSelection([]).state(of: red) == .none)

        #expect(selection.toggle(blue))
        #expect(selection.state(of: blue) == .all)
        #expect(!selection.toggle(red))
        #expect(selection.state(of: red) == .none)
    }
}
