import FormsCore
import SwiftUI

/// The questions for the person who has the device at the moment.
struct FormFillView: View {
    let model: FormModel

    var body: some View {
        if let gap = model.gap {
            ContentUnavailableView {
                Label("Nothing to fill in yet", systemImage: "list.bullet.clipboard")
            } description: {
                Text(gap)
            } actions: {
                Button("Go to the questions") { model.page = .questions }.buttonStyle(.borderedProminent)
            }
        } else if model.isSent {
            ContentUnavailableView {
                Label("Thank you", systemImage: "checkmark.circle")
            } description: {
                Text("Your answers are saved on this device.")
            } actions: {
                Button("Next person") { model.reset() }.buttonStyle(.borderedProminent)
            }
        } else {
            questions
        }
    }

    private var questions: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    ForEach(Array(model.form.questions.enumerated()), id: \.element.id) { index, question in
                        FormQuestionCard(model: model, question: question, number: index + 1).id(question.id)
                    }
                    Button { send(reader) } label: {
                        Text("Send").font(.headline).frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isSending)
                    .accessibilityIdentifier("send")
                }
                .frame(maxWidth: 640)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !model.form.title.isEmpty {
                Text(model.form.title).font(.system(.title, design: .serif, weight: .bold))
            }
            if !model.form.explanation.isEmpty { Text(model.form.explanation).foregroundStyle(Theme.quiet) }
        }
        .padding(.top, 8)
    }

    private func send(_ reader: ScrollViewProxy) {
        Task {
            guard let first = await model.send() else { return }
            withAnimation { reader.scrollTo(first, anchor: .top) }
        }
    }
}

/// One question on a sheet of its own.
private struct FormQuestionCard: View {
    let model: FormModel
    let question: FormQuestion
    let number: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                (Text(question.title(number: number)) + Text(question.isRequired ? " *" : "").foregroundStyle(.red))
                    .font(.headline)
                    .accessibilityLabel(question.title(number: number) + (question.isRequired ? ", required" : ""))
                if !question.explanation.isEmpty {
                    Text(question.explanation).font(.subheadline).foregroundStyle(Theme.quiet)
                }
            }
            input
            if let problem = model.problems[question.id] {
                Label(problem.text, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.red)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(model.problems[question.id] == nil ? Theme.paperEdge : .red, lineWidth: 1)
        }
    }

    private var words: Binding<String> {
        Binding { model.draft[question.id].text } set: { words in model.answer(question.id) { $0.text = words } }
    }

    @ViewBuilder private var input: some View {
        switch question.kind {
        case .text:
            TextField("Your answer", text: words, axis: question.isLong ? .vertical : .horizontal)
                .textFieldStyle(.roundedBorder)
                .lineLimit(question.isLong ? 3...12 : 1...1)
                .accessibilityIdentifier("answer \(number)")
        case .choice: FormChoiceInput(model: model, question: question)
        case .rating: FormRatingInput(model: model, question: question)
        case .signature: FormSignatureInput(model: model, question: question)
        case .file: FormFileInput(model: model, question: question)
        }
    }
}
