import UIKit

/// One of up to four parts of the grid. Rows and columns that stay in their place have parts of their own.
final class SheetPaneView: UIView {
    let pane: SheetGeometry.Pane
    let tiles = CALayer()
    /// Charts and pictures.
    let objects = UIView()
    let marks: SheetMarksView

    init(pane: SheetGeometry.Pane) {
        self.pane = pane
        marks = SheetMarksView(pane: pane)
        super.init(frame: .zero)
        // Cells are white, also in dark mode, because the colors of a file are made for it.
        backgroundColor = .white
        clipsToBounds = true
        isUserInteractionEnabled = false
        layer.addSublayer(tiles)
        addSubview(objects)
        addSubview(marks)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ geometry: SheetGeometry, _ marks: SheetMarksView.Marks) {
        frame = geometry.frame(of: pane)
        isHidden = frame.isEmpty
        if isHidden { return }
        self.marks.frame = bounds
        self.marks.show(marks, geometry)
    }
}
