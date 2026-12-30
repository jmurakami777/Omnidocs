import Combine
import PDFCore
import SwiftUI

/// All fields of a form, page by page. A part of the panel beside the pages.
struct PDFFormView: View {
    @FocusState private var focus: String?
    /// Whether the author and the user agree to changes.
    @State private var isReady = false
    /// Whether a field has the keyboard.
    @State private var isTyping = false
    let model: PDFModel
    /// The name of the field that the user has touched on the page.
    @Binding var field: String?
    let go: (Int) -> Void
    let sign: (PDFField.Place) -> Void
    let makePermanent: () -> Void

    var body: some View {
        if let editor = model.stage?.editor {
            if editor.contents.form.groups.isEmpty {
                ContentUnavailableView(
                    "No form", systemImage: "list.bullet.rectangle",
                    description: Text("This file has no fields to fill in. The tool \"Text\" writes anywhere.")
                )
            } else {
                fields(of: editor)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func fields(of editor: PDFEditor) -> some View {
        let form = editor.contents.form
        return ScrollViewReader { scroll in
            Form {
                status(of: editor)
                ForEach(form.groups) { group in
                    Section {
                        ForEach(group.fields) { field in
                            PDFFieldRow(editor: editor, field: field, focus: $focus, sign: sign).id(field.id)
                        }
                        .disabled(!isReady)
                    } header: {
                        Button("Page \(model.info.title(of: group.page))") { go(group.page) }
                            .font(.footnote)
                            .textCase(nil)
                            .accessibilityHint("Shows the page")
                    }
                }
                if isReady {
                    Section {
                        Button("Make the answers permanent", systemImage: "lock.doc", action: makePermanent)
                    } footer: {
                        Text("The answers become a part of the pages, and the fields are gone.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            // Before that, the fields do not take the keyboard.
            .task(id: isReady ? field : nil) {
                guard isReady, let name = field else { return }
                scroll.scrollTo(name, anchor: .center)
                await type(in: name)
                if !Task.isCancelled { field = nil }
            }
            .onReceive(Self.keyboardIsTaken) { _ in isTyping = true }
        }
        .task(id: model.stage?.id) { await prepare() }
    }

    @ViewBuilder private func status(of editor: PDFEditor) -> some View {
        if !isReady {
            Section { Button("Fill in the form", systemImage: "pencil") { Task { await prepare() } } }
        } else if let summary = editor.contents.form.summary(of: editor.changes) {
            Text(summary).font(.footnote).foregroundStyle(Theme.quiet).listRowBackground(Color.clear)
        }
    }

    /// While a sheet is still coming, iOS forgets who asked for the keyboard. Nobody knows when it is there, so this
    /// asks until a field answers.
    private func type(in name: String) async {
        if focus == name { return }
        isTyping = false
        for _ in 0..<6 {
            focus = name
            try? await Task.sleep(for: .leaving)
            if isTyping || Task.isCancelled { return }
            focus = nil
            await Task.yield()
        }
    }

    private static let keyboardIsTaken = NotificationCenter.default
        .publisher(for: UITextField.textDidBeginEditingNotification)
        .merge(with: NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification))

    private func prepare() async {
        isReady = await model.attempt { try await model.prepare(for: .filling) } != nil
    }
}

/// One field, with whatever suits it.
private struct PDFFieldRow: View {
    let editor: PDFEditor
    let field: PDFField
    let focus: FocusState<String?>.Binding
    let sign: (PDFField.Place) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            control.disabled(!field.canFill && field.kind != .signature)
            if let remark {
                Text(remark.text).font(.caption).foregroundStyle(remark.isProblem ? Color.red : Theme.quiet)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var value: PDFFieldValue { editor.value(of: field) }
    private var label: String { field.isRequired ? "\(field.label) *" : field.label }

    private var remark: (text: String, isProblem: Bool)? {
        if field.kind == .signature {
            return ("A signature by hand is a picture. OmniDocs cannot sign with a certificate.", false)
        }
        if field.isReadOnly { return ("The author has locked this field.", false) }
        // An empty field is not a mistake yet. The line above the form counts those.
        if !value.isEmpty, let problem = field.problem(with: value) { return (problem, true) }
        if field.isCalculated {
            return ("The author's file calculates this field in Adobe Acrobat. Here you have to do it yourself.", false)
        }
        return nil
    }

    // MARK: Controls

    @ViewBuilder private var control: some View {
        switch field.kind {
        case .text(let isMultiline, _): entry(isMultiline ? .vertical : .horizontal)
        case .number: entry(.horizontal).keyboardType(.numbersAndPunctuation)
        case .date(let format):
            PDFDateRow(label: label, format: PDFDateFormat(format), id: field.id, focus: focus, text: text)
        case .checkbox(let on): Toggle(label, isOn: isChosen(on, else: nil))
        case .radio(let options): picker(options)
        case .list(let options, let canType, let takesSeveral, _):
            if takesSeveral {
                several(options)
            } else if canType {
                entry(.horizontal)
                suggestions(options)
            } else {
                picker(options)
            }
        case .signature: signature
        case .button: EmptyView()
        }
    }

    private func entry(_ axis: Axis) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Theme.quiet)
            TextField(label, text: text, prompt: Text("Empty"), axis: axis)
                .focused(focus, equals: field.id)
                .autocorrectionDisabled()
                .accessibilityIdentifier("field \(field.id)")
        }
    }

    private func picker(_ options: [PDFField.Option]) -> some View {
        Picker(label, selection: choice) {
            Text("Nothing").tag(String?.none)
            ForEach(options) { Text($0.title).tag(Optional($0.value)) }
        }
        .pickerStyle(.menu)
    }

    private func several(_ options: [PDFField.Option]) -> some View {
        let chosen = options.filter { value.isChosen($0.value) }.map(\.title).joined(separator: ", ")
        return DisclosureGroup(chosen.isEmpty ? label : "\(label): \(chosen)") {
            ForEach(options) { option in
                Toggle(option.title, isOn: Binding {
                    value.isChosen(option.value)
                } set: { _ in
                    editor.fill(field, with: value.toggling(option.value))
                })
            }
        }
    }

    private func suggestions(_ options: [PDFField.Option]) -> some View {
        Menu("Choose from the list", systemImage: "chevron.up.chevron.down") {
            ForEach(options) { option in
                Button(option.title) { editor.fill(field, with: .choice(option.value)) }
            }
        }
        .font(.footnote)
    }

    @ViewBuilder private var signature: some View {
        LabeledContent(label) {
            if let place = field.places.first { Button("Sign by hand") { sign(place) } }
        }
    }

    // MARK: Values

    /// For a line of a list, the file can store something else than what people read.
    private var text: Binding<String> {
        let options = if case .list(let options, _, _, _) = field.kind { options } else { [PDFField.Option]() }
        return Binding {
            options.first { $0.value == value.text }?.title ?? value.text
        } set: { typed in
            editor.fill(field, with: .text(options.first { $0.title == typed }?.value ?? typed))
        }
    }

    private var choice: Binding<String?> {
        Binding { value.isEmpty ? nil : value.text } set: { editor.fill(field, with: .choice($0)) }
    }

    private func isChosen(_ choice: String, else other: String?) -> Binding<Bool> {
        Binding { value.isChosen(choice) } set: { editor.fill(field, with: .choice($0 ? choice : other)) }
    }
}

/// A date can be typed as the form wants it, or chosen in a calendar.
private struct PDFDateRow: View {
    @State private var showsCalendar = false
    let label: String
    let format: PDFDateFormat
    let id: String
    let focus: FocusState<String?>.Binding
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Theme.quiet)
            HStack {
                TextField(label, text: $text, prompt: Text(format.example))
                    .focused(focus, equals: id)
                    .accessibilityIdentifier("field \(id)")
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                Button("Calendar", systemImage: "calendar") { showsCalendar = true }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(minWidth: 44, minHeight: 32)
                    .popover(isPresented: $showsCalendar) { calendar }
            }
        }
    }

    private var calendar: some View {
        VStack {
            DatePicker(label, selection: date, displayedComponents: components)
                .datePickerStyle(.graphical)
                // The form knows no time zones.
                .environment(\.timeZone, PDFDay.zone)
                .frame(minWidth: 320)
            Button("Done") {
                // The day that is shown counts, also when nobody has touched it.
                text = format.text(for: date.wrappedValue)
                showsCalendar = false
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .presentationCompactAdaptation(.sheet)
        .presentationDetents([.medium, .large])
    }

    private var components: DatePickerComponents {
        format.pattern.contains("H") || format.pattern.contains("h") ? [.date, .hourAndMinute] : .date
    }

    private var date: Binding<Date> {
        Binding { format.date(from: text) ?? PDFDay.now() } set: { text = format.text(for: $0) }
    }
}
