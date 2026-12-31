import FormsCore
import PencilKit
import PhotosUI
import SwiftUI

/// Answers to choose from, and room for an own one.
struct FormChoiceInput: View {
    let model: FormModel
    let question: FormQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(question.options.enumerated()), id: \.element.id) { index, option in
                line(option, number: index + 1)
            }
            if question.allowsOther {
                TextField("Another answer", text: own, axis: .vertical).textFieldStyle(.roundedBorder).padding(.top, 6)
            }
        }
    }

    private func line(_ option: FormOption, number: Int) -> some View {
        let isChosen = model.draft[question.id].options.contains(option.id)
        let empty = question.allowsSeveral ? "square" : "circle"
        let full = question.allowsSeveral ? "checkmark.square.fill" : "largecircle.fill.circle"
        return Button { model.choose(option.id, in: question) } label: {
            HStack(spacing: 12) {
                Image(systemName: isChosen ? full : empty)
                    .font(.title3)
                    .foregroundStyle(isChosen ? Color.accentColor : Theme.quiet)
                Text(option.title.isEmpty ? "Answer \(number)" : option.title)
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var own: Binding<String> {
        Binding { model.draft[question.id].text } set: { model.write($0, instead: question) }
    }
}

/// Stars. A second touch on the same one takes the answer back.
struct FormRatingInput: View {
    let model: FormModel
    let question: FormQuestion

    var body: some View {
        let rating = model.draft[question.id].rating ?? 0
        // Ten stars need two lines on an iPhone.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 52), spacing: 4)], alignment: .leading) {
            ForEach(1...question.steps, id: \.self) { step in
                Button {
                    model.answer(question.id) { $0.rating = rating == step ? nil : step }
                } label: {
                    Image(systemName: step <= rating ? "star.fill" : "star")
                        .font(.title2)
                        .foregroundStyle(step <= rating ? Theme.star : Theme.quiet)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(step) of \(question.steps)")
                .accessibilityAddTraits(step == rating ? .isSelected : [])
            }
        }
    }
}

struct FormSignatureInput: View {
    @State private var isSigning = false
    let model: FormModel
    let question: FormQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let file = model.draft[question.id].files.first, let data = model.content(of: file) {
                FormPicture(data: data).accessibilityLabel("Signature")
                HStack {
                    Button("Sign again", action: sign)
                    Spacer()
                    Button("Remove", role: .destructive) { model.answer(question.id) { $0.files = [] } }
                }
                .frame(minHeight: 44)
            } else {
                Button("Sign here", systemImage: "signature", action: sign)
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $isSigning) { pad }
    }

    /// Otherwise the keyboard of the last answer would come back and cover the rest of the form.
    private func sign() {
        Keyboard.hide()
        isSigning = true
    }

    private var pad: some View {
        NavigationStack {
            SignaturePad { drawing, size in
                if let data = drawing.picture(size) {
                    model.attach(data, named: "Signature.png", to: question.id, replaces: true)
                }
                isSigning = false
            }
            .navigationTitle("Signature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { isSigning = false } } }
        }
        .presentationDetents([.medium, .large])
        // Otherwise a line downwards would close the sheet.
        .interactiveDismissDisabled()
    }
}

extension PKDrawing {
    /// Black on white, also when the device is in dark mode.
    @MainActor
    fileprivate func picture(_ size: CGSize) -> Data? {
        guard size.width > 0, size.height > 0 else { return nil }
        let area = CGRect(origin: .zero, size: size)
        var data: Data?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let lines = image(from: area, scale: 2)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            data = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
                UIColor.white.setFill()
                context.fill(area)
                lines.draw(in: area)
            }
        }
        return data
    }
}

/// A small picture from a file.
struct FormPicture: View {
    @State private var picture: UIImage?
    let data: Data

    var body: some View {
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, minHeight: 100, maxHeight: 100)
        .background(Color.white, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Theme.paperEdge, lineWidth: 1) }
        .task(id: data) {
            picture = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 600, height: 300))
        }
    }
}

/// Files of other apps, and photos.
struct FormFileInput: View {
    @State private var isChoosing = false
    @State private var photo: PhotosPickerItem?
    let model: FormModel
    let question: FormQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.draft[question.id].files) { file in
                HStack {
                    FormAttachmentLabel(attachment: file)
                    Spacer()
                    Button("Remove \(file.name)", systemImage: "xmark.circle.fill") {
                        model.answer(question.id) { $0.files.removeAll { $0.id == file.id } }
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Theme.quiet)
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
            HStack(spacing: 12) {
                Button("Add a file", systemImage: "paperclip") { isChoosing = true }
                PhotosPicker(selection: $photo, matching: .images) { Label("Add a photo", systemImage: "photo") }
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.item]) { result in
            Task {
                guard let url = await model.file.attempt({ try result.get() }) else { return }
                await model.attach(url, to: question.id)
            }
        }
        .onChange(of: photo) { _, photo in
            guard let photo else { return }
            self.photo = nil
            Task { await add(photo) }
        }
    }

    /// Without the place where the photo was taken.
    private func add(_ photo: PhotosPickerItem) async {
        let person = model.draft.id
        let picture = await model.file.attempt {
            try await model.file.jobs.run("Preparing the picture") { _ in
                try PictureFile(try await photo.loadTransferable(type: Data.self) ?? Data())
            }
        }
        guard let picture, model.draft.id == person else { return }
        model.attach(picture.data, named: "Photo.\(picture.kind)", to: question.id)
    }
}

struct FormAttachmentLabel: View {
    let attachment: FormAttachment

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.name).lineLimit(2)
                Text(Int64(attachment.size), format: .byteCount(style: .file))
                    .font(.footnote)
                    .foregroundStyle(Theme.quiet)
            }
        } icon: {
            Image(systemName: "paperclip")
        }
    }
}
