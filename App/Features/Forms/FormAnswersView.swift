import FormsCore
import QuickLook
import SwiftUI

/// Everything that people have sent so far, the newest first.
struct FormAnswersView: View {
    @State private var shown: FormResponse.ID?
    @State private var deleted: Set<FormResponse.ID>?
    let model: FormModel

    var body: some View {
        if model.responses.isEmpty {
            ContentUnavailableView(
                "No answers yet", systemImage: "tray",
                description: Text("Answers that are sent on this device appear here.")
            )
        } else {
            list
        }
    }

    private var list: some View {
        List {
            Section("\(model.responses.count) answers") {
                ForEach(Array(model.responses.enumerated().reversed()), id: \.element.id) { index, response in
                    line(response, number: index + 1)
                        .swipeActions {
                            Button("Delete", role: .destructive) { deleted = [response.id] }
                        }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationDestination(item: $shown) { FormResponseView(model: model, id: $0) }
        .confirmationDialog(
            "Delete this answer?", isPresented: isDeleting, titleVisibility: .visible, presenting: deleted
        ) { ids in
            Button("Delete", role: .destructive) { Task { await model.delete(ids) } }
        } message: { _ in
            Text("Its files are deleted as well. This cannot be undone.")
        }
    }

    private func line(_ response: FormResponse, number: Int) -> some View {
        Button { shown = response.id } label: {
            HStack(spacing: 12) {
                Text("\(number)").font(.headline.monospacedDigit()).foregroundStyle(Theme.quiet).frame(minWidth: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary(of: response)).foregroundStyle(Color.primary).lineLimit(1)
                    Text(response.date, format: .dateTime.day().month().year().hour().minute())
                        .font(.footnote)
                        .foregroundStyle(Theme.quiet)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.quiet)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
    }

    /// The first answer in words, which is usually a name.
    private func summary(of response: FormResponse) -> String {
        model.form.allQuestions.lazy.map { $0.words(of: response[$0.id]) }.first { !$0.isEmpty } ?? "Files only"
    }

    private var isDeleting: Binding<Bool> {
        Binding { deleted != nil } set: { if !$0 { deleted = nil } }
    }
}

/// All answers of one person.
private struct FormResponseView: View {
    /// The file exists only as long as the copy is held here.
    @State private var preview: TemporaryCopy?
    let model: FormModel
    let id: FormResponse.ID

    var body: some View {
        if let response = model.responses.first(where: { $0.id == id }) {
            List {
                ForEach(Array(model.form.questions.enumerated()), id: \.element.id) { index, question in
                    Section(question.title(number: index + 1)) { answer(response[question.id], to: question) }
                }
                ForEach(model.form.removedQuestions.filter { !response[$0.id].isEmpty }) { question in
                    Section("\(question.title) (removed question)") { answer(response[question.id], to: question) }
                }
            }
            .navigationTitle(response.date.formatted(date: .abbreviated, time: .shortened))
            .navigationBarTitleDisplayMode(.inline)
            .quickLookPreview(file)
        }
    }

    @ViewBuilder private func answer(_ answer: FormAnswer, to question: FormQuestion) -> some View {
        let words = question.words(of: answer)
        if answer.isEmpty { Text("No answer").foregroundStyle(Theme.quiet) }
        if !words.isEmpty { Text(words).textSelection(.enabled) }
        ForEach(answer.files) { file in
            Button { Task { preview = await model.open(file) } } label: { FormAttachmentLabel(attachment: file) }
                .frame(minHeight: 44)
        }
    }

    private var file: Binding<URL?> {
        Binding { preview?.items.first } set: { if $0 == nil { preview = nil } }
    }
}
