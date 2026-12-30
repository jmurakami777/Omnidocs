import SlideCore
import SwiftUI

/// One slide as large as possible, with everything that the speaker has drawn on it.
struct PresentedSlide: View {
    private struct Key: Equatable {
        let slide: Int
        let width: Double
    }

    @Environment(\.displayScale) private var sharpness
    @State private var image: UIImage?
    @State private var width = 0.0
    let show: PresenterModel
    let slide: Int
    let pictures: SlidePictures
    /// With the laser and the lines. Not for the small picture of the next slide.
    let isLive: Bool

    var body: some View {
        let size = show.deck.size
        Color.black
            .aspectRatio(size.width / max(size.height, 1), contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable() } }
            .overlay { if isLive { marks } }
            .overlay { if isLive, show.isBlack { Color.black } }
            .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { width = $0 }
            .task(id: Key(slide: slide, width: width)) {
                guard width > 0 else { return }
                let new = await SlideRenderer.image(
                    show.deck, slide, width: width, scale: min(sharpness, max(3_840 / width, 1)), pictures: pictures
                )
                if !Task.isCancelled, let new { image = new }
            }
    }

    private var marks: some View {
        Canvas { context, size in
            for stroke in show.drawn {
                var path = Path()
                path.addLines(stroke.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
                let style = StrokeStyle(lineWidth: size.width / 240, lineCap: .round, lineJoin: .round)
                context.stroke(path, with: .color(Color(uiColor: UIColor(rgb: stroke.color))), style: style)
            }
            guard let laser = show.laser else { return }
            let radius = size.width / 90, center = CGPoint(x: laser.x * size.width, y: laser.y * size.height)
            func circle(_ radius: Double) -> Path {
                Path(ellipseIn: CGRect(
                    x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius
                ))
            }
            context.fill(circle(radius * 1.8), with: .color(.red.opacity(0.25)))
            context.fill(circle(radius), with: .color(.red))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
