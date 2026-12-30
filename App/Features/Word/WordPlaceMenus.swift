import SwiftUI
import WordCore

/// What can be done with the thing at the cursor: a table, a picture, a link or a comment.
struct WordPlaceMenus: View {
    @Environment(\.followLink) private var followLink
    let model: WordModel
    @Binding var display: WordScreen.Display

    var body: some View {
        if let table = model.selection.table { tableMenu(table) }
        if let picture = model.selection.picture { pictureMenu(picture) }
        if let link = model.selection.link { linkMenu(link) }
        if !model.selection.comments.isEmpty, model.story == .body {
            Button("Show the comment", systemImage: "text.bubble.fill") { display.showsComments = true }
        }
    }

    private func run(_ command: WordCommand) {
        Task { await model.run(command) }
    }

    private func tableMenu(_ table: WordSelection.Table) -> some View {
        Menu("Table", systemImage: "tablecells.fill") {
            Section {
                Button("Row above", systemImage: "arrow.up.to.line") { run(.addRowAbove) }
                Button("Row below", systemImage: "arrow.down.to.line") { run(.addRowBelow) }
                Button("Column on the left", systemImage: "arrow.left.to.line") { run(.addColumnLeft) }
                Button("Column on the right", systemImage: "arrow.right.to.line") { run(.addColumnRight) }
            }
            Section {
                if table.canMerge {
                    Button("Merge the cells", systemImage: "arrow.right.and.line.vertical.and.arrow.left") {
                        run(.mergeCells)
                    }
                } else {
                    if table.canMergeRight { Button("Merge with the next cell") { run(.mergeRight) } }
                    if table.canMergeDown { Button("Merge with the cell below") { run(.mergeDown) } }
                }
                if table.canSplit { Button("Split the cell", systemImage: "square.split.2x1") { run(.splitCell) } }
            }
            Section {
                Button("Delete the row", systemImage: "trash", role: .destructive) { run(.deleteRow) }
                Button("Delete the column", systemImage: "trash", role: .destructive) { run(.deleteColumn) }
                Button("Delete the table", systemImage: "trash", role: .destructive) { run(.deleteTable) }
            }
        }
        .accessibilityIdentifier("place.table")
    }

    private func pictureMenu(_ picture: WordSelection.Picture) -> some View {
        Menu("Picture", systemImage: "photo.fill") {
            Section("Width") {
                ForEach([0.25, 0.5, 0.75, 1], id: \.self) { part in
                    Button(part.formatted(.percent)) {
                        if let size = model.size(of: picture, part: part) {
                            run(.pictureSize(width: size.width, height: size.height))
                        }
                    }
                }
            }
            Button("Description", systemImage: "text.below.photo") { display.sheet = .description(picture.label) }
            Button("Delete", systemImage: "trash", role: .destructive) { run(.deleteSelection) }
        }
    }

    private func linkMenu(_ link: String) -> some View {
        Menu("Link", systemImage: "link") {
            // A place in the same file has no address for other apps.
            if !link.hasPrefix("#"), let address = URL(string: link) {
                Button("Open \(link)", systemImage: "arrow.up.right.square") { followLink(address) }
            }
            Button("Change the link", systemImage: "pencil") {
                display.sheet = .link(address: link, asksForText: false)
            }
            Button("Remove the link", systemImage: "xmark", role: .destructive) { run(.link("")) }
        }
    }
}
