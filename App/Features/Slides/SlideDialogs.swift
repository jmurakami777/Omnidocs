import PhotosUI
import SlideCore
import SwiftUI

enum SlideDialog: Identifiable {
    case layout, shapes, design, background, explanation
    case share(TemporaryCopy)

    var id: String {
        switch self {
        case .layout: "layout"
        case .shapes: "shapes"
        case .design: "design"
        case .background: "background"
        case .explanation: "explanation"
        case .share: "share"
        }
    }
}

extension View {
    func slideDialogs(
        _ model: SlideModel, _ pictures: SlidePictures, _ display: Binding<SlideScreen.Display>
    ) -> some View {
        modifier(SlideDialogs(model: model, pictures: pictures, display: display))
    }
}

private struct SlideDialogs: ViewModifier {
    @State private var photo: PhotosPickerItem?
    let model: SlideModel
    let pictures: SlidePictures
    @Binding var display: SlideScreen.Display

    func body(content: Content) -> some View {
        content
            .sheet(item: $display.dialog) { dialog in view(for: dialog) }
            .photosPicker(isPresented: isChoosing(from: .photos), selection: $photo, matching: .images)
            .fileImporter(isPresented: isChoosing(from: .files), allowedContentTypes: [.image]) { result in
                insert { try PictureFile(try result.get()) }
            }
            .onChange(of: photo) { _, photo in
                guard let photo else { return }
                self.photo = nil
                insert { try PictureFile(try await photo.loadTransferable(type: Data.self) ?? Data()) }
            }
    }

    private func isChoosing(from source: SlideScreen.PictureSource) -> Binding<Bool> {
        Binding { display.pictureSource == source } set: { if !$0 { display.pictureSource = nil } }
    }

    private func insert(_ picture: @escaping @Sendable () async throws -> PictureFile) {
        let isForBackground = display.isForBackground
        display.isForBackground = false
        Task {
            await model.file.attempt {
                let picture = try await model.file.jobs.run("Preparing the picture") { _ in try await picture() }
                if isForBackground {
                    let background = Deck.Background.picture(picture.data, fileExtension: picture.kind)
                    await model.setBackground(background, isForAll: false)
                } else {
                    await model.add(picture)
                }
            }
        }
    }

    @ViewBuilder private func view(for dialog: SlideDialog) -> some View {
        switch dialog {
        case .layout: SlideLayoutPicker(model: model, pictures: pictures)
        case .shapes: SlideShapePicker(model: model)
        case .design: SlideDesignPicker(model: model)
        case .background:
            SlideBackgroundPicker(model: model) {
                display.isForBackground = true
                display.pictureSource = .photos
            }
        case .explanation: SlideExplanationView(model: model)
        case .share(let copy): ShareSheet(files: copy.items)
        }
    }
}

/// A sheet with a title and a way out.
private struct SlideSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            ScrollView { content.padding() }
                .background(Theme.desk)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// How a new slide is divided.
private struct SlideLayoutPicker: View {
    @Environment(\.dismiss) private var dismiss
    let model: SlideModel
    let pictures: SlidePictures

    var body: some View {
        SlideSheet(title: "New slide") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], spacing: 18) {
                ForEach(model.deck?.layouts ?? []) { layout in
                    Button {
                        dismiss()
                        Task { await model.addSlide(layout.id) }
                    } label: {
                        VStack(spacing: 6) {
                            if let deck = model.deck {
                                SlideLayoutPicture(deck: deck, layout: layout, pictures: pictures)
                                    .overlay { Rectangle().stroke(Theme.paperEdge) }
                            }
                            Text(layout.name).font(.caption).foregroundStyle(.primary).lineLimit(2)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(layout.name)
                }
            }
        }
    }
}

private struct SlideLayoutPicture: View {
    @Environment(\.displayScale) private var sharpness
    @State private var image: UIImage?
    let deck: Deck
    let layout: Deck.Layout
    let pictures: SlidePictures

    var body: some View {
        Color.white
            .aspectRatio(deck.size.width / max(deck.size.height, 1), contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable() } }
            .task {
                image = await SlideRenderer.image(
                    deck, 0, scene: deck.scene(ofLayout: layout.id), width: 180, scale: sharpness,
                    pictures: pictures, options: .init(showsEmptyFields: true)
                )
            }
    }
}

private struct SlideShapePicker: View {
    @Environment(\.dismiss) private var dismiss
    let model: SlideModel

    var body: some View {
        SlideSheet(title: "Shapes") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 12)], spacing: 12) {
                ForEach(Deck.shapes, id: \.self) { name in
                    Button {
                        dismiss()
                        Task { await model.add(.shape(name)) }
                    } label: {
                        Canvas { context, size in
                            let outlines = Deck.outline(of: name, size: size)
                            for path in outlines {
                                context.stroke(Path(CGPath.slide(path)), with: .color(.accentColor), lineWidth: 1.5)
                            }
                        }
                        .frame(width: 44, height: 34)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(Theme.paper, in: .rect(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.title(of: name))
                    .accessibilityIdentifier("shape.\(name)")
                }
            }
        }
    }

    /// "roundRect" becomes "Round rect".
    static func title(of name: String) -> String {
        var words = ""
        for letter in name {
            if letter.isUppercase { words += " " }
            words += letter.lowercased()
        }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

private struct SlideDesignPicker: View {
    let model: SlideModel

    var body: some View {
        let current = model.deck?.design(of: model.slide)
        SlideSheet(title: "Theme") {
            VStack(spacing: 12) {
                ForEach(Deck.Design.all) { design in
                    Button { Task { await model.setDesign(design) } } label: { row(design, current == design) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(design.id)
                        .accessibilityAddTraits(current == design ? .isSelected : [])
                }
                Text("Colours and fonts change on all slides. What has a colour of its own keeps it.")
                    .font(.footnote).foregroundStyle(Theme.quiet)
            }
        }
    }

    private func row(_ design: Deck.Design, _ isChosen: Bool) -> some View {
        let title = OfficeFont.font(design.titleFont, size: 20, isBold: false, isItalic: false)
        let text = OfficeFont.font(design.textFont, size: 13, isBold: false, isItalic: false)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(design.id).font(Font(title))
                Text(design.textFont).font(Font(text)).foregroundStyle(Theme.quiet)
            }
            Spacer()
            HStack(spacing: 0) {
                ForEach(Array(design.colors.dropFirst(4).prefix(6).enumerated()), id: \.offset) { _, color in
                    Color(uiColor: UIColor(rgb: color)).frame(width: 20, height: 30)
                }
            }
            .clipShape(.rect(cornerRadius: 5))
            Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.accentColor)
        }
        .padding(12)
        .background(Theme.paper, in: .rect(cornerRadius: 10))
        .contentShape(.rect)
    }
}

private struct SlideBackgroundPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isForAll = false
    let model: SlideModel
    let choosePicture: () -> Void

    var body: some View {
        SlideSheet(title: "Background") {
            VStack(alignment: .leading, spacing: 18) {
                Toggle("For all slides", isOn: $isForAll)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 10)], spacing: 10) {
                    ForEach(SlidePalette.colors(of: model)) { color in
                        Button { set(.paint(color.paint)) } label: {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(color.color).stroke(Theme.paperEdge)
                                .frame(height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.title)
                    }
                }
                Button("As in the layout", systemImage: "arrow.uturn.backward") { set(.layout) }
                Button("A picture from the photos", systemImage: "photo") {
                    dismiss()
                    // iOS shows nothing new while this sheet is still leaving.
                    Task {
                        try? await Task.sleep(for: .leaving)
                        choosePicture()
                    }
                }
            }
        }
    }

    private func set(_ background: Deck.Background) {
        Task { await model.setBackground(background, isForAll: isForAll) }
    }
}

/// Words for people who cannot see a picture.
private struct SlideExplanationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    let model: SlideModel

    var body: some View {
        NavigationStack {
            SwiftUI.Form {
                TextField("What can be seen?", text: $text, axis: .vertical).lineLimit(3...6)
                    .accessibilityIdentifier("explanation")
            }
            .navigationTitle("Description")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        dismiss()
                        Task { await model.explain(text) }
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { text = model.chosen?.explanation ?? "" }
    }
}
