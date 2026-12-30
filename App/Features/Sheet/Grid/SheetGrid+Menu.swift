import FormulaCore
import SheetCore
import UIKit

/// What can be done with the chosen cells, beside the finger.
extension SheetGrid: @MainActor UIEditMenuInteractionDelegate {
    func showMenu(at point: CGPoint) {
        let place = convert(point, to: scroll)
        menu?.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: place))
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        guard let content else { return nil }
        if let id = content.object { return UIMenu(children: objectActions(id)) }
        let range = content.selection.range
        var actions = clipActions
        if range.isWholeColumns {
            actions += lineActions(.columns)
        } else if range.isWholeRows {
            actions += lineActions(.rows)
        } else {
            actions += cellActions(content)
        }
        return UIMenu(children: actions)
    }

    /// Next to the cells and not over them.
    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration
    ) -> CGRect {
        guard let content else { return .null }
        if let object = content.shown.objects.first(where: { $0.id == content.object }) {
            return frame(of: object, in: content.shown).map { convert($0, to: scroll) } ?? .null
        }
        let isWhole = content.selection.isWhole
        guard !isWhole, let frame = geometry.frame(of: content.selection.range) else { return .null }
        return convert(frame, to: scroll)
    }

    private func action(_ title: String, _ symbol: String? = nil, _ work: @escaping @MainActor () async -> Void)
        -> UIAction {
        UIAction(title: title, image: symbol.flatMap { UIImage(systemName: $0) }) { _ in Task { await work() } }
    }

    /// With the names that iOS knows, it does not ask whether the app may paste.
    private var clipActions: [UIMenuElement] {
        var actions: [UIMenuElement] = [
            UICommand(title: "Cut", action: #selector(UIResponderStandardEditActions.cut)),
            UICommand(title: "Copy", action: #selector(UIResponderStandardEditActions.copy)),
        ]
        guard UIPasteboard.general.hasStrings else { return actions }
        actions.append(UICommand(title: "Paste", action: #selector(UIResponderStandardEditActions.paste)))
        if keyboard.clipboard.isOwn, model.clip != nil {
            let model = model
            actions.append(UIMenu(title: "Paste only", children: [
                action("The values") { await model.paste(nil, .values) },
                action("The look") { await model.paste(nil, .looks) },
            ]))
        }
        return actions
    }

    private func cellActions(_ content: Content) -> [UIMenuElement] {
        let model = model, cell = content.selection.active
        var actions: [UIMenuElement] = []
        if content.selection.isOneCell || content.shown.merges.contains(content.selection.range) {
            actions.append(action("Edit") { [weak self] in
                model.beginEditing()
                self?.keyboard.open()
            })
        }
        actions.append(action("Clear") { await model.clear() })
        actions.append(action("Fill") { [weak self] in self?.isFilling = true })
        if let comment = content.shown.sheet.comments[cell] {
            actions.append(action("Comment") { model.file.notice = "\(cell.name): \(comment.text)" })
        }
        let address = CellAddress(sheet: content.shown.sheet.id, cell: cell)
        if content.shown.state.stale.contains(address) || content.shown.state.circular.contains(address) {
            actions.append(action("What is wrong?") { await model.explain(cell) })
        }
        let insert = [
            action("Row above") { await model.insert(.rows) },
            action("Row below") { await model.insert(.rows, isAfter: true) },
            action("Column to the left") { await model.insert(.columns) },
            action("Column to the right") { await model.insert(.columns, isAfter: true) },
        ]
        let delete = [
            action("Rows") { await model.delete(.rows) }, action("Columns") { await model.delete(.columns) },
        ]
        return actions + [UIMenu(title: "Insert", children: insert), UIMenu(title: "Delete", children: delete)]
    }

    private func lineActions(_ axis: ReferenceChange.Axis) -> [UIMenuElement] {
        let model = model, isRows = axis == .rows
        var actions: [UIMenuElement] = [
            action(isRows ? "Insert above" : "Insert left") { await model.insert(axis) },
            action(isRows ? "Insert below" : "Insert right") { await model.insert(axis, isAfter: true) },
            action("Delete") { await model.delete(axis) }, action("Clear") { await model.clear() },
            action("Hide") { await model.hide(axis) }, action("Show hidden") { await model.unhide(axis) },
        ]
        if !isRows { actions.append(action("Fit width") { await model.fitColumns(model.selection.range.columns) }) }
        return actions
    }

    private func objectActions(_ id: Int) -> [UIMenuElement] {
        let model = model
        var actions: [UIMenuElement] = []
        if model.chart(id) != nil { actions.append(action("Edit chart") { [weak self] in self?.present(.chart(id)) }) }
        let delete = action("Delete", "trash") { await model.deleteObject(id) }
        delete.attributes = .destructive
        return actions + [delete]
    }
}
