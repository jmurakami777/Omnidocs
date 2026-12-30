import FormulaCore
import SheetCore
import SwiftUI
import UIKit

/// The text of the active cell, above the sheet.
struct SheetTextField: UIViewRepresentable {
    let model: SheetModel
    let keyboard: SheetKeyboard
    // Values, so that SwiftUI knows when something is different.
    let text: String
    let edit: SheetEdit?
    let mentions: [SheetMention]
    let sheet: Int

    func makeUIView(context: Context) -> SheetTextView {
        let view = SheetTextView(model: model, keyboard: keyboard)
        keyboard.attach(view)
        return view
    }

    func updateUIView(_ view: SheetTextView, context: Context) { view.show(text, edit, mentions) }

    /// Grows with a long text, up to four lines.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SheetTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let line = uiView.font?.lineHeight ?? 20, margin = uiView.textContainerInset.top * 2
        let most = edit == nil ? line + margin : 4 * line + margin
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: min(max(height, line + margin), most))
    }
}

/// While no cell is changed, all of the text is selected without showing it. So the first letter replaces it, as in
/// every program for tables, also when several keys make one Korean letter.
final class SheetTextView: UITextView {
    private let model: SheetModel
    private let keyboard: SheetKeyboard
    /// An empty one keeps the keyboard of iOS away, while keys of a real keyboard still arrive.
    private let noKeyboard = UIView()
    /// Somebody has begun to type without going into the cell. Then arrows go to the next cell.
    private var isQuick = false
    private var isShowing = false
    private var isInsertingLine = false
    private var tapToEdit: UITapGestureRecognizer?

    private static let font = UIFont.preferredFont(forTextStyle: .body)

    init(model: SheetModel, keyboard: SheetKeyboard) {
        self.model = model
        self.keyboard = keyboard
        super.init(frame: .zero, textContainer: nil)
        font = Self.font
        adjustsFontForContentSizeCategory = true
        backgroundColor = .clear
        textContainerInset = UIEdgeInsets(top: 11, left: 4, bottom: 11, right: 4)
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        inlinePredictionType = .no
        returnKeyType = .next
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        inputView = noKeyboard
        tintColor = .clear
        accessibilityIdentifier = "formula"
        accessibilityLabel = "Text of the cell"
        delegate = self
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
        tapToEdit = tap
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private var isEditing: Bool { model.edit != nil }
    private var words: String { text ?? "" }

    // MARK: Showing

    func show(_ text: String, _ edit: SheetEdit?, _ mentions: [SheetMention]) {
        isShowing = true
        defer { isShowing = false }
        tintColor = edit == nil ? .clear : .tintColor
        if edit == nil { isQuick = false }
        // Half a Korean letter would get lost.
        guard markedTextRange == nil else { return }
        if words != text { self.text = text }
        color(mentions)
        let end = words.utf16.count
        let wanted = edit.map { NSRange(location: min($0.cursor, end), length: 0) } ?? NSRange(location: 0, length: end)
        if let edit, selectedRange.length > 0, selectedRange.upperBound == edit.cursor { return }
        if selectedRange != wanted { selectedRange = wanted }
        if edit == nil { contentOffset = .zero }
    }

    /// The names of cells have the same colors as the frames around them.
    private func color(_ mentions: [SheetMention]) {
        let all = NSRange(location: 0, length: textStorage.length)
        textStorage.beginEditing()
        textStorage.setAttributes([.font: Self.font, .foregroundColor: UIColor.label], range: all)
        for mention in mentions where mention.place.upperBound <= all.length {
            let color = SheetMarksView.mentionColors[mention.color % SheetMarksView.mentionColors.count]
            textStorage.addAttribute(
                .foregroundColor, value: color,
                range: NSRange(location: mention.place.lowerBound, length: mention.place.count)
            )
        }
        textStorage.endEditing()
        typingAttributes = [.font: Self.font, .foregroundColor: UIColor.label]
    }

    func showKeyboard(_ isShown: Bool) {
        let new = isShown ? nil : noKeyboard
        guard inputView !== new else { return }
        inputView = new
        reloadInputViews()
    }

    override func resignFirstResponder() -> Bool {
        let hasLost = super.resignFirstResponder()
        if hasLost { keyboard.noteLoss() }
        return hasLost
    }

    // MARK: Beginning and ending

    @objc private func tapped() {
        guard !isEditing else { return }
        model.beginEditing()
        keyboard.open()
    }

    /// The gestures of text fields would show the selection that nobody shall see.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if recognizer === tapToEdit { return !isEditing }
        guard isEditing else { return false }
        isQuick = false
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    private func commit(_ direction: Workbook.Direction?) {
        if markedTextRange != nil {
            unmarkText()
            note()
        }
        if model.startCommit(direction) == nil { isQuick = false }
    }

    /// Tells the model what the field has now.
    private func note() {
        guard !isShowing else { return }
        let text = words, cursor = selectedRange.upperBound
        if model.edit == nil {
            model.beginEditing(with: text)
            isQuick = true
            // The sheet can be protected.
            if model.edit == nil { return show(model.typed, nil, []) }
        }
        if model.edit?.text != text || model.edit?.cursor != cursor { model.edit?.typed(text, cursor: cursor) }
    }

    // MARK: Keys

    override var keyCommands: [UIKeyCommand]? {
        guard markedTextRange == nil else { return endingKeys }
        return isEditing ? endingKeys + (isQuick && model.edit?.isFormula == false ? arrows([[]]) : []) : movingKeys
    }

    private func key(_ input: String, _ modifiers: UIKeyModifierFlags = [], _ action: Selector) -> UIKeyCommand {
        let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
        command.wantsPriorityOverSystemBehavior = true
        return command
    }

    private func arrows(_ modifiers: [UIKeyModifierFlags]) -> [UIKeyCommand] {
        let keys = [
            UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputLeftArrow,
            UIKeyCommand.inputRightArrow,
        ]
        return modifiers.flatMap { modifier in keys.map { key($0, modifier, #selector(moveCell)) } }
    }

    private var endingKeys: [UIKeyCommand] {
        [
            key("\r", [], #selector(goOn)), key("\r", .shift, #selector(goOn)),
            key("\r", .alternate, #selector(insertLine)), key("\t", [], #selector(goAcross)),
            key("\t", .shift, #selector(goAcross)), key(UIKeyCommand.inputEscape, [], #selector(giveUp)),
        ]
    }

    private var movingKeys: [UIKeyCommand] {
        let letters: [(String, UIKeyModifierFlags, Selector)] = [
            ("b", .command, #selector(toggleBold)), ("i", .command, #selector(toggleItalic)),
            ("u", .command, #selector(toggleLine)), ("z", .command, #selector(undoLast)),
            ("z", [.command, .shift], #selector(redoLast)), ("d", .command, #selector(fillDown)),
            ("r", .command, #selector(fillAcross)), (UIKeyCommand.inputDelete, [], #selector(clearCells)),
        ]
        return endingKeys + arrows([[], .shift, .command, [.command, .shift]])
            + letters.map { key($0.0, $0.1, $0.2) }
    }

    @objc private func moveCell(_ command: UIKeyCommand) {
        let direction: Workbook.Direction = switch command.input {
        case UIKeyCommand.inputUpArrow: .up
        case UIKeyCommand.inputDownArrow: .down
        case UIKeyCommand.inputLeftArrow: .left
        default: .right
        }
        if isEditing { return commit(direction) }
        let modifiers = command.modifierFlags
        model.move(direction, isExtending: modifiers.contains(.shift), isJumping: modifiers.contains(.command))
    }

    @objc private func goOn(_ command: UIKeyCommand) { commit(command.modifierFlags.contains(.shift) ? .up : .down) }
    @objc private func goAcross(_ command: UIKeyCommand) {
        commit(command.modifierFlags.contains(.shift) ? .left : .right)
    }

    @objc private func insertLine() {
        isInsertingLine = true
        insertText("\n")
        isInsertingLine = false
    }

    @objc private func giveUp() {
        if isEditing { return run { await $0.cancelEditing() } }
        keyboard.clipboard.forget()
    }

    @objc private func toggleBold() { run { await $0.format(.bold(!$0.look.isBold)) } }
    @objc private func toggleItalic() { run { await $0.format(.italic(!$0.look.isItalic)) } }
    @objc private func toggleLine() { run { await $0.format(.underline($0.look.underline == nil ? .single : nil)) } }
    @objc private func undoLast() { run { await $0.undo() } }
    @objc private func redoLast() { run { await $0.redo() } }
    @objc private func fillDown() { run { await $0.fill(isDown: true) } }
    @objc private func fillAcross() { run { await $0.fill(isDown: false) } }
    @objc private func clearCells() { run { await $0.clear() } }

    private func run(_ work: @escaping @MainActor (SheetModel) async -> Void) {
        let model = model
        Task { await work(model) }
    }

    override func deleteBackward() {
        if isEditing || markedTextRange != nil { super.deleteBackward() } else { clearCells() }
    }

    /// Shaking the device or three fingers must not bring back letters of another cell.
    override var undoManager: UndoManager? { isEditing ? super.undoManager : nil }

    // MARK: Copying

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if isEditing { return super.canPerformAction(action, withSender: sender) }
        switch action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(selectAll(_:)): return true
        case #selector(paste(_:)): return UIPasteboard.general.hasStrings
        default:
            // The own keys come through here too.
            return keyCommands?.contains { $0.action == action } ?? false
        }
    }

    override func copy(_ sender: Any?) {
        if isEditing { super.copy(sender) } else { Task { await keyboard.clipboard.copy(isCut: false) } }
    }

    override func cut(_ sender: Any?) {
        if isEditing { super.cut(sender) } else { Task { await keyboard.clipboard.copy(isCut: true) } }
    }

    override func paste(_ sender: Any?) {
        if isEditing { super.paste(sender) } else { Task { await keyboard.clipboard.paste() } }
    }

    override func selectAll(_ sender: Any?) {
        if isEditing { return super.selectAll(sender) }
        guard let sheet = model.shown?.sheet else { return }
        let all = CellRange(rows: 0...CellPosition.rows - 1, columns: 0...CellPosition.columns - 1)
        model.choose(SheetSelection(all, in: sheet))
    }
}

extension SheetTextView: UITextViewDelegate {
    func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n", !isInsertingLine else { return true }
        commit(.down)
        return false
    }

    func textViewDidChange(_ view: UITextView) { note() }

    func textViewDidChangeSelection(_ view: UITextView) {
        guard !isShowing, let edit = model.edit, markedTextRange == nil, edit.text == words else { return }
        if edit.cursor != selectedRange.upperBound { model.edit?.typed(words, cursor: selectedRange.upperBound) }
    }
}
