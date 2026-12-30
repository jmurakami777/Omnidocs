import PDFCore
import PDFEngine
import SwiftUI
import UniformTypeIdentifiers

/// The pages in their new order. Touching selects them, and holding one lets the user drag it somewhere else.
struct PDFPageGrid<Actions: View>: View {
    /// Declared in project.yml. Other apps never see it.
    private nonisolated static var dragType: UTType { UTType(exportedAs: "com.omnidocs.pdf-pages") }

    /// What the finger holds, and the page over which it is.
    @State private var dragged: Set<PDFPageID> = []
    @State private var target: PDFPageID?
    let organizer: PDFOrganizer
    let start: PDFPageID
    @ViewBuilder let actions: (PDFPlacedPage) -> Actions

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 14)], spacing: 18) {
                    ForEach(Array(organizer.pages.enumerated()), id: \.element.id) { index, page in
                        cell(page, at: index).id(page.id)
                    }
                }
                .padding()
                .animation(.snappy, value: organizer.pages)
            }
            .onAppear { scroll.scrollTo(start, anchor: .center) }
            .onChange(of: organizer.pages.count) { old, new in
                // New pages are selected.
                if new > old, let first = organizer.selectedPages.first { scroll.scrollTo(first, anchor: .center) }
            }
        }
    }

    private func cell(_ page: PDFPlacedPage, at index: Int) -> some View {
        let isSelected = organizer.selection.contains(page.id)
        return PDFPageCell(
            picture: PDFPagePicture(organizer: organizer, page: page), number: index + 1,
            origin: organizer.origin(of: page, at: index), isSelected: isSelected
        )
        .overlay { if target == page.id { edge(before: index) } }
        .contentShape(.rect)
        .onTapGesture { organizer.toggle(page.id) }
        .contextMenu { actions(page) }
        .onDrag {
            dragged = organizer.pages(at: page.id)
            return Self.provider
        } preview: {
            let count = organizer.pages(at: page.id).count
            Label(count == 1 ? "Page \(index + 1)" : "\(count) pages", systemImage: "doc.on.doc")
                .padding(12)
                .background(Theme.paper, in: .rect(cornerRadius: 10))
        }
        .onDrop(of: [Self.dragType], delegate: PDFPageDrop(
            page: page.id, organizer: organizer, dragged: $dragged, target: $target
        ))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(index + 1)" + (organizer.origin(of: page, at: index).map { ", \($0)" } ?? ""))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityActions { actions(page) }
    }

    /// Where the pages will be when the finger lets go.
    private func edge(before index: Int) -> some View {
        let isForward = organizer.pages.firstIndex { dragged.contains($0.id) }.map { $0 < index } ?? false
        return Capsule()
            .fill(Color.accentColor)
            .frame(width: 4)
            .frame(maxWidth: .infinity, alignment: isForward ? .trailing : .leading)
            .padding(.horizontal, -9)
            .allowsHitTesting(false)
    }

    private nonisolated static var provider: NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: dragType.identifier, visibility: .ownProcess
        ) { finish in
            finish(Data(), nil)
            return nil
        }
        return provider
    }
}

private struct PDFPageDrop: DropDelegate {
    let page: PDFPageID
    let organizer: PDFOrganizer
    @Binding var dragged: Set<PDFPageID>
    @Binding var target: PDFPageID?

    func validateDrop(info: DropInfo) -> Bool { !dragged.isEmpty && !dragged.contains(page) }
    func dropEntered(info: DropInfo) { target = page }
    func dropExited(info: DropInfo) { if target == page { target = nil } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        organizer.drop(dragged, on: page)
        dragged = []
        target = nil
        return true
    }
}

private struct PDFPageCell: View {
    let picture: PDFPagePicture
    let number: Int
    let origin: String?
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 6) {
            picture
                .clipShape(.rect(cornerRadius: 3))
                .overlay {
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(isSelected ? Color.accentColor : Theme.paperEdge, lineWidth: isSelected ? 3 : 1)
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.white : Theme.quiet, Color.accentColor)
                        .background(Circle().fill(Color.white.opacity(0.85)))
                        .padding(5)
                }
                .frame(height: 146, alignment: .bottom)
            VStack(spacing: 0) {
                Text("\(number)").font(.caption.weight(isSelected ? .bold : .regular)).monospacedDigit()
                Text(origin ?? " ").font(.caption2).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
            }
        }
    }
}

/// One page as it is going to be: turned, cropped, or blank.
struct PDFPagePicture: View {
    private static let size = CGSize(width: 320, height: 320)

    @State private var image: UIImage?
    let organizer: PDFOrganizer
    let page: PDFPlacedPage
    /// Everything of the page, but turned as the user wants it.
    var isWhole = false
    var size = Self.size

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image.part(isWhole ? nil : page.crop, of: organizer.original(page), turn: page.rotation))
                    .resizable()
                    .scaledToFit()
            } else {
                Rectangle().fill(Color.white).aspectRatio(ratio, contentMode: .fit)
            }
        }
        .task(id: page.source) { image = await picture() }
    }

    private var ratio: CGFloat {
        guard let size = organizer.size(of: page), size.height > 0 else { return 0.707 }
        return size.width / size.height
    }

    /// Nil for a blank page.
    private func picture() async -> UIImage? {
        switch page.source {
        case .original(let number):
            await (organizer.stage.file as? any PDFDrawing)?.thumbnail(of: number, size: size)
        case .file(let id, let number):
            await (organizer.additions[id]?.reader as? any PDFDrawing)?.thumbnail(of: number, size: size)
        case .blank: nil
        }
    }
}

extension UIImage {
    /// What is left of a page, turned clockwise.
    /// - Parameters:
    ///   - area: in the units of the page. Nil for all of it.
    ///   - page: what the picture shows.
    fileprivate func part(_ area: PDFArea?, of page: PDFContents.Page?, turn: Int) -> UIImage {
        guard let cgImage else { return self }
        var picture = cgImage
        if let area, let page {
            let place = PDFPlacement(page, width: Double(cgImage.width)).place(of: area)
            picture = cgImage.cropping(to: place.rect) ?? cgImage
        }
        let orientation: UIImage.Orientation = switch turn {
        case 90: .right
        case 180: .down
        case 270: .left
        default: .up
        }
        return UIImage(cgImage: picture, scale: scale, orientation: orientation)
    }
}
