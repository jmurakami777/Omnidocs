import Observation
import SheetCore
import UIKit

/// Brings together the grid, the line above it and the keyboard. The text field is always the first one to get keys, so
/// that somebody with a keyboard can go through the cells and type at once.
@MainActor
@Observable
final class SheetKeyboard {
    /// The keyboard of iOS is on the screen.
    fileprivate(set) var isOpen = false
    @ObservationIgnored let clipboard: SheetClipboard
    @ObservationIgnored fileprivate(set) weak var view: SheetTextView?

    init(model: SheetModel) { clipboard = SheetClipboard(model: model) }

    func attach(_ view: SheetTextView) { self.view = view }

    func open() {
        isOpen = true
        view?.showKeyboard(true)
        takeFocus()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        view?.showKeyboard(false)
    }

    func takeFocus() {
        if view?.isFirstResponder == false { view?.becomeFirstResponder() }
    }

    /// Another field has taken the keyboard, or the user has put it away.
    func noteLoss() { if isOpen { close() } }
}

/// Copies between cells, and to and from other apps.
@MainActor
final class SheetClipboard {
    private let model: SheetModel
    private var count = -1

    init(model: SheetModel) { self.model = model }

    /// Nothing else was copied since, so everything about the cells is known, and not only their text.
    var isOwn: Bool { count == UIPasteboard.general.changeCount }

    func copy(isCut: Bool) async {
        guard let text = await model.copy(isCut: isCut) else { return }
        UIPasteboard.general.string = text
        count = UIPasteboard.general.changeCount
    }

    func paste() async {
        if isOwn, model.clip != nil { return await model.paste(nil) }
        guard let text = UIPasteboard.general.string else { return }
        await model.paste(text)
    }

    /// Takes away the frame around what was copied.
    func forget() { model.clip = nil }
}
