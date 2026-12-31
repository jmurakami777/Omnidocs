import FormsCore
import SwiftUI

/// All questions, to add, change and move them.
struct FormQuestionsView: View {
    @State private var edited: FormQuestion.ID?
    @State private var isChoosing = false
    /// The kind that was touched in the list of kinds.
    @State private var chosen: FormQuestion.Kind?
    let model: FormModel

    var body: some View {
        List {
            Section("Form") {
                TextField("Title", text: words(\.title), axis: .vertical)
                    .font(.title3.weight(.semibold))
                    .accessibilityIdentifier("form title")
                TextField("What it is about", text: words(\.explanation), axis: .vertical)
            }
            Section {
                ForEach(Array(model.form.questions.enumerated()), id: \.element.id) { index, question in
                    line(question, number: index + 1)
                }
                .onMove { places, target in model.edit { $0.move(places, to: target) } }
                .onDelete { places in
                    for id in places.map({ model.form.questions[$0].id }) { model.remove(id) }
                }
                addButton
            } header: {
                Text("Questions")
            } footer: {
                if model.form.questions.count > 1 { Text("Hold a question to move it.") }
            }
            if !model.form.removedQuestions.isEmpty { removed }
        }
        .scrollContentBackground(.hidden)
        .navigationDestination(item: $edited) { FormQuestionEditor(model: model, id: $0) }
        .sheet(isPresented: $isChoosing, onDismiss: add) { FormKindList(chosen: $chosen) }
    }

    private func line(_ question: FormQuestion, number: Int) -> some View {
        Button { edited = question.id } label: {
            HStack(spacing: 12) {
                Image(systemName: question.kind.symbol).foregroundStyle(Color.accentColor).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(question.title(number: number)).foregroundStyle(Color.primary)
                    Text(question.isRequired ? "\(question.kind.title), required" : question.kind.title)
                        .font(.footnote)
                        .foregroundStyle(Theme.quiet)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.quiet)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityHint("Opens the question")
    }

    private var addButton: some View {
        Button {
            chosen = nil
            isChoosing = true
        } label: {
            Label("Add a question", systemImage: "plus")
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .disabled(model.form.questions.count >= FormsCore.Form.mostQuestions)
        .accessibilityIdentifier("add question")
    }

    private func add() {
        guard let kind = chosen else { return }
        chosen = nil
        let question = FormQuestion(kind, options: kind == .choice ? ["", ""] : [])
        model.edit { $0.add(question) }
        edited = question.id
    }

    private var removed: some View {
        Section {
            ForEach(model.form.removedQuestions) { question in
                HStack {
                    Text(question.title.isEmpty ? question.kind.title : question.title).foregroundStyle(Theme.quiet)
                    Spacer()
                    Button("Restore") { model.edit { $0.restore(question.id) } }
                        .disabled(model.form.questions.count >= FormsCore.Form.mostQuestions)
                }
            }
        } header: {
            Text("Removed questions")
        } footer: {
            Text("Nobody is asked any more, but the answers so far stay and are exported.")
        }
    }

    private func words(_ path: WritableKeyPath<FormsCore.Form, String> & Sendable) -> Binding<String> {
        Binding { model.form[keyPath: path] } set: { words in model.edit { $0[keyPath: path] = words } }
    }
}

/// What a new question can ask for.
private struct FormKindList: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var chosen: FormQuestion.Kind?

    var body: some View {
        NavigationStack {
            List(FormQuestion.Kind.allCases, id: \.self) { kind in
                Button {
                    chosen = kind
                    dismiss()
                } label: {
                    Label(kind.title, systemImage: kind.symbol)
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .contentShape(.rect)
                }
            }
            .navigationTitle("New question")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Everything about one question.
private struct FormQuestionEditor: View {
    @FocusState private var isWriting: Bool
    let model: FormModel
    let id: FormQuestion.ID

    var body: some View {
        if let question = model.form.question(id) {
            List {
                Section {
                    TextField("Question", text: value(\.title, of: question), axis: .vertical)
                        .focused($isWriting)
                        .accessibilityIdentifier("question title")
                    TextField("Explanation", text: value(\.explanation, of: question), axis: .vertical)
                    Toggle("An answer is required", isOn: value(\.isRequired, of: question))
                }
                details(of: question)
            }
            .navigationTitle(question.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { isWriting = question.title.isEmpty }
        }
    }

    @ViewBuilder private func details(of question: FormQuestion) -> some View {
        switch question.kind {
        case .text: Section { Toggle("Room for several lines", isOn: value(\.isLong, of: question)) }
        case .rating:
            Section {
                Stepper("\(question.steps) stars", value: value(\.steps, of: question), in: FormQuestion.steps)
            }
        case .choice:
            Section("To choose from") {
                ForEach(Array(question.options.enumerated()), id: \.element.id) { index, option in
                    TextField("Answer \(index + 1)", text: title(of: option), axis: .vertical)
                        .accessibilityIdentifier("option \(index + 1)")
                }
                .onDelete { places in
                    for option in places.map({ question.options[$0].id }) { model.remove(option, of: id) }
                }
                Button("Add an answer", systemImage: "plus") { change { $0.addOption() } }
                    .disabled(question.options.count >= FormsCore.Form.mostOptions)
            }
            Section {
                Toggle("Several answers are possible", isOn: value(\.allowsSeveral, of: question))
                Toggle("People can write their own answer", isOn: value(\.allowsOther, of: question))
            }
        case .signature, .file: EmptyView()
        }
    }

    private func change(_ change: (inout FormQuestion) -> Void) {
        model.edit { $0.change(id, change) }
    }

    private func value<Value: Sendable>(
        _ path: WritableKeyPath<FormQuestion, Value> & Sendable, of question: FormQuestion
    ) -> Binding<Value> {
        Binding { model.form.question(id)?[keyPath: path] ?? question[keyPath: path] } set: { value in
            change { $0[keyPath: path] = value }
        }
    }

    private func title(of option: FormOption) -> Binding<String> {
        Binding { model.form.question(id)?.options.first { $0.id == option.id }?.title ?? "" } set: { title in
            change { $0.renameOption(option.id, to: title) }
        }
    }
}
