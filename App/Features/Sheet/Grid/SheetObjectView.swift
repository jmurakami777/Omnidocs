import SheetCore
import SwiftUI
import UIKit

/// A chart, a picture, or the place of something that the app only keeps.
final class SheetObjectView: UIView {
    private var content: SheetObject.Content?
    private var data: SheetChartData?
    private var zoom = 0.0
    private var inner: UIView?
    private let handle = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        handle.backgroundColor = SheetMarksView.green
        handle.layer.borderColor = UIColor.white.cgColor
        handle.layer.borderWidth = 1.5
        handle.layer.cornerRadius = SheetMarksView.handleSize / 2
        addSubview(handle)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var isChosen = false {
        didSet {
            handle.isHidden = !isChosen
            layer.borderColor = SheetMarksView.green.cgColor
            layer.borderWidth = isChosen ? 2 : 0
        }
    }

    func show(_ object: SheetObject, in shown: ShownSheet, zoom: Double) {
        let data = shown.charts[object.id]
        guard content != object.content || self.data != data || self.zoom != zoom else { return }
        let isSamePicture = content == object.content && data == nil && inner is UIImageView
        (content, self.data, self.zoom) = (object.content, data, zoom)
        // A picture only has another size.
        if isSamePicture { return }
        switch object.content {
        case .chart(let chart):
            guard let data else { return replace(with: Self.placeholder("Chart", zoom)) }
            let configuration = UIHostingConfiguration { SheetChartView(chart: chart, data: data, zoom: zoom) }
                .margins(.all, 0)
            if let inner = inner as? UIView & UIContentView {
                inner.configuration = configuration
            } else {
                replace(with: configuration.makeContentView())
            }
        case .picture(let name):
            let view = UIImageView()
            view.contentMode = .scaleToFill
            replace(with: view)
            load(name, shown, into: view)
        case .other(let title): replace(with: Self.placeholder(title, zoom))
        }
    }

    private func replace(with view: UIView) {
        inner?.removeFromSuperview()
        inner = view
        insertSubview(view, belowSubview: handle)
        setNeedsLayout()
    }

    private func load(_ name: String, _ shown: ShownSheet, into view: UIImageView) {
        Task { [weak view] in view?.image = await Self.picture(name, shown) }
    }

    /// Small enough for the screen. Photos can have more points than the whole display.
    private nonisolated static func picture(_ name: String, _ shown: ShownSheet) async -> UIImage? {
        guard let data = try? shown.book.media(name), let image = UIImage(data: data) else { return nil }
        let largest = max(image.size.width, image.size.height), most = 1_600.0
        guard largest > most else { return image.preparingForDisplay() }
        let ratio = most / largest
        return image.preparingThumbnail(
            of: CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        )
    }

    private static func placeholder(_ title: String, _ zoom: Double) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 12 * zoom)
        label.textColor = UIColor(rgb: 0x5B635E)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.backgroundColor = UIColor(rgb: 0xF2F3EE)
        label.layer.borderColor = UIColor(rgb: 0xC6CCC4).cgColor
        label.layer.borderWidth = 1
        return label
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        inner?.frame = bounds
        let size = SheetMarksView.handleSize
        handle.frame = CGRect(x: bounds.maxX - size / 2, y: bounds.maxY - size / 2, width: size, height: size)
    }
}
