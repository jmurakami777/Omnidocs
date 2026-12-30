import SheetCore
import UIKit

/// The pictures of the cells. They are drawn away from the main actor, and old ones stay until the new ones are there.
@MainActor
final class SheetTiles {
    private struct Stamp: Equatable {
        let sheet, version: Int
        let scale: Double
    }

    private struct Key: Hashable {
        let tile: SheetGeometry.Tile
        let zoom: Double
    }

    private struct Picture {
        let layer: CALayer
        var stamp: Stamp
    }

    /// So many are drawn at once.
    private static let atOnce = 4

    private var pictures: [Key: Picture] = [:]
    private var geometry: SheetGeometry?
    private var shown: ShownSheet?
    private var scale = 2.0
    /// While two fingers are on the screen, the old pictures become larger or smaller.
    private var isZooming = false
    private var work: Task<Void, Never>?
    private let home: (SheetGeometry.Pane) -> CALayer?

    /// - Parameter home: the layer for the pictures of a part of the screen.
    init(home: @escaping (SheetGeometry.Pane) -> CALayer?) { self.home = home }

    func update(_ geometry: SheetGeometry, _ shown: ShownSheet, scale: Double, isZooming: Bool) {
        if self.shown?.sheet.id != shown.sheet.id { clear() }
        (self.geometry, self.shown, self.scale, self.isZooming) = (geometry, shown, scale, isZooming)
        for (key, picture) in pictures { place(picture.layer, key) }
        guard work == nil else { return }
        if nextOrders().isEmpty { return forget() }
        work = Task { [weak self] in await self?.paint() }
    }

    private func clear() {
        for picture in pictures.values { picture.layer.removeFromSuperlayer() }
        pictures = [:]
    }

    private func place(_ layer: CALayer, _ key: Key) {
        guard let geometry else { return }
        let ratio = geometry.zoom / key.zoom, start = geometry.start(of: key.tile.pane), frame = key.tile.frame
        layer.frame = CGRect(
            x: frame.minX * ratio - start.x, y: frame.minY * ratio - start.y, width: frame.width * ratio,
            height: frame.height * ratio
        )
    }

    // MARK: Drawing

    private func paint() async {
        while true {
            let orders = nextOrders()
            if orders.isEmpty { break }
            let images = await Self.images(orders)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (order, image) in zip(orders, images) { take(image, order) }
            CATransaction.commit()
        }
        work = nil
        forget()
    }

    private nonisolated static func images(_ orders: [SheetPainter.Order]) async -> [UIImage?] {
        await withTaskGroup(of: (Int, UIImage).self) { group in
            for (index, order) in orders.enumerated() {
                group.addTask { (index, await SheetPainter.image(order)) }
            }
            var images = [UIImage?](repeating: nil, count: orders.count)
            for await (index, image) in group { images[index] = image }
            return images
        }
    }

    private func take(_ image: UIImage?, _ order: SheetPainter.Order) {
        // The user can be on another sheet already.
        guard let image, order.shown.sheet.id == shown?.sheet.id else { return }
        let key = Key(tile: order.tile, zoom: order.zoom)
        let layer = pictures[key]?.layer ?? CALayer()
        layer.contents = image.cgImage
        layer.contentsScale = order.scale
        if layer.superlayer == nil { home(order.tile.pane)?.addSublayer(layer) }
        pictures[key] = Picture(layer: layer, stamp: stamp(order.shown, order.scale))
        place(layer, key)
    }

    private func stamp(_ shown: ShownSheet, _ scale: Double) -> Stamp {
        Stamp(sheet: shown.sheet.id, version: shown.state.version, scale: scale)
    }

    /// Those that can be seen come first.
    private func nextOrders() -> [SheetPainter.Order] {
        guard let geometry, let shown, !isZooming else { return [] }
        let stamp = stamp(shown, scale)
        func missing(margin: Int) -> [SheetGeometry.Tile] {
            SheetGeometry.Pane.allCases.flatMap { geometry.tiles(in: $0, margin: margin) }
                .filter { pictures[Key(tile: $0, zoom: geometry.zoom)]?.stamp != stamp }
        }
        let seen = missing(margin: 0), wanted = seen.isEmpty ? missing(margin: 1) : seen
        return wanted.prefix(Self.atOnce).map {
            SheetPainter.Order(shown: shown, tile: $0, zoom: geometry.zoom, scale: scale)
        }
    }

    /// Drops the pictures that are far away or have another size.
    private func forget() {
        guard let geometry, !isZooming else { return }
        let near = Set(SheetGeometry.Pane.allCases.flatMap { geometry.tiles(in: $0, margin: 1) })
        for (key, picture) in pictures where key.zoom != geometry.zoom || !near.contains(key.tile) {
            picture.layer.removeFromSuperlayer()
            pictures[key] = nil
        }
    }
}
