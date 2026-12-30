import SwiftUI

/// Points and numbers, and their levels.
struct WordListButtons: View {
    let model: WordModel

    var body: some View {
        WordToggle("Bullets", "list.bullet", isOn: model.selection.list == .bullet) { run(.list(.bullet)) }
        WordToggle("Numbers", "list.number", isOn: model.selection.list == .number) { run(.list(.number)) }
        Button("Less indent", systemImage: "decrease.indent") { run(.indent(-1)) }
        Button("More indent", systemImage: "increase.indent") { run(.indent(1)) }
    }

    private func run(_ command: WordCommand) {
        Task { await model.run(command) }
    }
}

/// Everything about whole paragraphs.
struct WordParagraphMenu: View {
    private static let lines = [1.0, 1.15, 1.5, 2, 2.5, 3], spaces = [0.0, 6, 12, 18, 24]

    let model: WordModel

    var body: some View {
        Menu("Paragraph", systemImage: symbol) {
            Section {
                ForEach(WordCommand.Alignment.allCases, id: \.self) { alignment in
                    WordChoiceButton(
                        alignment.title, alignment.symbol, isChosen: alignment.rawValue == model.selection.alignment
                    ) {
                        run(.align(alignment))
                    }
                }
            }
            Menu("Line spacing", systemImage: "arrow.up.and.down.text.horizontal") {
                ForEach(Self.lines, id: \.self) { lines in
                    WordChoiceButton(lines.formatted(), isChosen: lines == model.selection.lineHeight) {
                        run(.lineHeight(lines))
                    }
                }
            }
            space("Space above", model.selection.before) { .space(before: $0, after: model.selection.after) }
            space("Space below", model.selection.after) { .space(before: model.selection.before, after: $0) }
            Button("Outline with numbers", systemImage: "list.number") { run(.list(.outline)) }
        }
    }

    private var symbol: String {
        WordCommand.Alignment(rawValue: model.selection.alignment ?? "")?.symbol ?? "text.alignleft"
    }

    private func space(
        _ title: String, _ value: Double?, _ command: @escaping (Double) -> WordCommand
    ) -> some View {
        Menu(title) {
            ForEach(Self.spaces, id: \.self) { points in
                WordChoiceButton(points == 0 ? "None" : "\(points.formatted()) pt", isChosen: points == value ?? 0) {
                    run(command(points))
                }
            }
        }
    }

    private func run(_ command: WordCommand) {
        Task { await model.run(command) }
    }
}

extension WordCommand.Alignment {
    fileprivate var title: String {
        switch self {
        case .left: "Left"
        case .center: "Centred"
        case .right: "Right"
        case .justify: "Justified"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .left: "text.alignleft"
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        case .justify: "text.justify"
        }
    }
}
