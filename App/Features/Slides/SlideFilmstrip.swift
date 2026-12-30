import SlideCore
import SwiftUI
import UniformTypeIdentifiers

/// All slides as small pictures. Holding one lets the user drag it somewhere else.
struct SlideFilmstrip: View {
    /// Declared in project.yml. Other apps never see it.
    private nonisolated static var dragType: UTType { UTType(exportedAs: "com.omnidocs.slide") }

    @State private var dragged: Int?
    @State private var target: Int?
    let model: SlideModel
    let pictures: SlidePictures
    let isVertical: Bool

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(isVertical ? .vertical : .horizontal) {
                if isVertical {
                    LazyVStack(spacing: 14) { cells }.padding(12)
                } else {
                    LazyHStack(spacing: 12) { cells }.padding(.horizontal, 16).padding(.vertical, 8)
                }
            }
            .scrollIndicators(.hidden)
            .background(Theme.desk)
            .onChange(of: model.slide) { _, slide in withAnimation { scroll.scrollTo(slide) } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Slides")
    }

    private var cells: some View {
        ForEach(Array(model.slides.enumerated()), id: \.element.id) { index, slide in cell(slide, index) }
    }

    @ViewBuilder private func cell(_ slide: Deck.Slide, _ index: Int) -> some View {
        let isChosen = slide.id == model.slide
        if let deck = model.deck {
            SlideThumbnail(deck: deck, slide: slide, index: index, pictures: pictures)
                .opacity(slide.isHidden ? 0.4 : 1)
                .clipShape(.rect(cornerRadius: 4))
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(isChosen ? Color.accentColor : Theme.paperEdge, lineWidth: isChosen ? 3 : 1)
                }
                .overlay(alignment: .bottomLeading) { number(index, slide.isHidden) }
                .overlay { if target == slide.id { edge(before: index) } }
                .contentShape(.rect)
                .onTapGesture { Task { await model.show(slide: slide.id) } }
                .contextMenu { actions(slide, index) }
                .onDrag {
                    dragged = slide.id
                    return Self.provider
                }
                .onDrop(of: [Self.dragType], delegate: SlideDrop(
                    slide: slide.id, index: index, model: model, dragged: $dragged, target: $target
                ))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Slide \(index + 1)" + (slide.isHidden ? ", hidden" : ""))
                .accessibilityIdentifier("slide.\(index + 1)")
                .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
                .accessibilityActions { actions(slide, index) }
                .id(slide.id)
        }
    }

    private func number(_ index: Int, _ isHidden: Bool) -> some View {
        HStack(spacing: 3) {
            Text("\(index + 1)").monospacedDigit()
            if isHidden { Image(systemName: "eye.slash") }
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 5).padding(.vertical, 2)
        .background(.black.opacity(0.65), in: .rect(cornerRadius: 4))
        .padding(4)
    }

    /// Where the slide will be when the finger lets go.
    private func edge(before index: Int) -> some View {
        let isForward = dragged.flatMap { model.deck?.index(of: $0) }.map { $0 < index } ?? false
        let side: Alignment = isVertical ? (isForward ? .bottom : .top) : (isForward ? .trailing : .leading)
        return Capsule()
            .fill(Color.accentColor)
            .frame(width: isVertical ? nil : 4, height: isVertical ? 4 : nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side)
            .padding(isVertical ? .vertical : .horizontal, -8)
            .allowsHitTesting(false)
    }

    @ViewBuilder private func actions(_ slide: Deck.Slide, _ index: Int) -> some View {
        Button("Duplicate", systemImage: "plus.square.on.square") { Task { await model.duplicate(slide: slide.id) } }
        Button(slide.isHidden ? "Show" : "Hide", systemImage: slide.isHidden ? "eye" : "eye.slash") {
            Task { await model.toggleHidden(slide: slide.id) }
        }
        if index > 0 {
            Button("Move forward", systemImage: "arrow.up") {
                Task { await model.move(slide: slide.id, to: index - 1) }
            }
        }
        if index < model.slides.count - 1 {
            Button("Move back", systemImage: "arrow.down") {
                Task { await model.move(slide: slide.id, to: index + 1) }
            }
        }
        // A presentation without slides makes no sense.
        if model.slides.count > 1 {
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task { await model.delete(slide: slide.id) }
            }
        }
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

private struct SlideDrop: DropDelegate {
    let slide: Int
    let index: Int
    let model: SlideModel
    @Binding var dragged: Int?
    @Binding var target: Int?

    func validateDrop(info: DropInfo) -> Bool { dragged != nil && dragged != slide }
    func dropEntered(info: DropInfo) { target = slide }
    func dropExited(info: DropInfo) { if target == slide { target = nil } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        guard let moved = dragged else { return false }
        dragged = nil
        target = nil
        Task { await model.move(slide: moved, to: index) }
        return true
    }
}

/// A small picture of a slide. It is painted again when something on it has changed.
struct SlideThumbnail: View {
    private struct Key: Equatable {
        let slide: Deck.Slide
        /// The number of the slide can be on it.
        let index: Int
        let look: UUID
        let width: Double
    }

    @Environment(\.displayScale) private var sharpness
    @State private var image: UIImage?
    @State private var width = 0.0
    let deck: Deck
    let slide: Deck.Slide
    let index: Int
    let pictures: SlidePictures

    var body: some View {
        Color.white
            .aspectRatio(deck.size.width / max(deck.size.height, 1), contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable() } }
            .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { width = $0 }
            .task(id: Key(slide: slide, index: index, look: deck.lookID, width: width)) {
                guard width > 0 else { return }
                let new = await SlideRenderer.image(
                    deck, slide.id, width: width, scale: sharpness, pictures: pictures
                )
                if !Task.isCancelled, let new { image = new }
            }
    }
}
