import SwiftUI
import WordCore

/// What people have said about the text. A column on the iPad, a sheet on the iPhone.
struct WordCommentsView: View {
    private struct Version: Equatable {
        let file: Int
        let isOpen: Bool
    }

    @State private var notes: [WordNote]?
    let model: WordModel
    @Binding var display: WordScreen.Display
    /// On the iPhone, where it covers the words that the user wants to see.
    let isSheet: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("Comments").font(.headline)
                Spacer()
                Button("New comment", systemImage: "plus") { edit(nil) }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(!model.selection.canComment)
                Button("Done") { display.showsComments = false }.fontWeight(.semibold)
            }
            .padding(.horizontal)
            .padding(.top, 12)
            if let notes, notes.isEmpty {
                ContentUnavailableView(
                    "No comments", systemImage: "text.bubble",
                    description: Text("Select some words, then touch the plus sign.")
                )
            } else {
                list
            }
        }
        .background(Theme.desk)
        .task(id: Version(file: model.file.version, isOpen: model.phase == .ready)) {
            if model.phase == .ready, model.story == .body { notes = await model.notes() }
        }
    }

    private var list: some View {
        List(notes ?? []) { note in
            WordNoteView(note: note, isHere: model.selection.comments.contains(note.id)) {
                Task { await model.run(.showComment(note.id)) }
                if isSheet { display.showsComments = false }
            } change: {
                edit(note.comment)
            } delete: {
                Task { await model.delete(note.comment) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    /// Two sheets cannot be on the screen, so this one has to go first.
    private func edit(_ comment: WordComment?) {
        if isSheet { display.showsComments = false }
        Task {
            if isSheet { try? await Task.sleep(for: .leaving) }
            display.sheet = .comment(comment)
        }
    }
}

private struct WordNoteView: View {
    let note: WordNote
    /// Whether the cursor is in its words.
    let isHere: Bool
    let show: () -> Void
    let change: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: show) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(note.comment.author.isEmpty ? "Without a name" : note.comment.author)
                            .font(.subheadline.weight(.semibold))
                        if let date = note.comment.date {
                            Text(date, format: .dateTime.day().month().year().hour().minute())
                                .font(.caption)
                                .foregroundStyle(Theme.quiet)
                        }
                    }
                    if let words = note.words {
                        Text(words)
                            .font(.footnote)
                            .foregroundStyle(Theme.quiet)
                            .lineLimit(2)
                            .padding(.leading, 8)
                            .overlay(alignment: .leading) { Rectangle().fill(Theme.star).frame(width: 2) }
                    }
                    Text(note.comment.text).font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(note.words == nil)
            Menu("More", systemImage: "ellipsis") {
                Button("Change", systemImage: "pencil", action: change)
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            }
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
        }
        .listRowBackground(isHere ? Color.accentColor.opacity(0.12) : Color.clear)
    }
}
