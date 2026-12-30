import StorageCore
import SwiftUI

/// Files as sheets on a desk, with a picture of the first page.
struct FileGrid: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let model: FolderModel
    @Binding var dialog: FileDialog?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .center, spacing: 26) {
                ForEach(model.visibleItems) { item in
                    FileButton(item: item, model: model, dialog: $dialog) {
                        FileCard(item: item, isSelected: model.isSelecting ? model.selection.contains(item.path) : nil)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }

    private var columns: [GridItem] {
        let minimum: CGFloat = textSize.isAccessibilitySize ? 200 : 104
        return [GridItem(.adaptive(minimum: minimum, maximum: 240), spacing: 18, alignment: .top)]
    }
}

private struct FileCard: View {
    private static let picture = CGSize(width: 104, height: 116)

    let item: FileItem
    let isSelected: Bool?

    var body: some View {
        VStack(spacing: 8) {
            FileThumbnail(item: item, size: Self.picture)
                .overlay(alignment: .topTrailing) {
                    if let isSelected {
                        SelectionMark(isOn: isSelected).background(Theme.paper, in: .circle).offset(x: 6, y: -6)
                    }
                }
            VStack(spacing: 2) {
                Text(item.name)
                    .font(.footnote.weight(.medium))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                Text(item.isFolder ? item.shortDateText : item.sizeText)
                    .font(.caption)
                    .foregroundStyle(Theme.quiet)
                    .lineLimit(1)
                FileMarksView(item: item)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(isSelected == true ? Color.accentColor.opacity(0.14) : .clear, in: .rect(cornerRadius: 12))
    }
}
