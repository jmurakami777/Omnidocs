import QuickLookThumbnailing
import StorageCore
import SwiftUI

/// Small pictures of the first page. iOS draws them, this only remembers them.
@MainActor
final class ThumbnailStore {
    private static let limit = 400

    private let cache = NSCache<NSString, UIImage>()
    private let library: any FileLibrary

    init(library: any FileLibrary) {
        self.library = library
        cache.countLimit = Self.limit
    }

    /// Nil when iOS cannot draw this type of file. A file in the cloud is not downloaded just for its picture.
    func image(for item: FileItem, size: CGSize, scale: CGFloat) async -> UIImage? {
        guard item.isDownloaded, !item.isFolder else { return nil }
        let version = item.modified?.timeIntervalSince1970 ?? 0
        let key = "\(item.path.place)|\(item.path.key)|\(version)|\(item.size)|\(size.width)" as NSString
        if let image = cache.object(forKey: key) { return image }

        guard let url = try? await library.url(for: item.path),
              let image = await Self.draw(url, size: size, scale: scale)
        else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private nonisolated static func draw(_ url: URL, size: CGSize, scale: CGFloat) async -> UIImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: size, scale: scale, representationTypes: .thumbnail
        )
        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { thumbnail, _ in
                continuation.resume(returning: thumbnail?.uiImage)
            }
        }
    }
}

/// The first page of a file, or its icon while there is no picture.
struct FileThumbnail: View {
    let item: FileItem
    let size: CGSize

    @Environment(AppServices.self) private var services
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 4))
                    .overlay { RoundedRectangle(cornerRadius: 4).stroke(Theme.paperEdge, lineWidth: 1) }
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            } else {
                FileIcon(item, width: min(size.width, size.height) * 0.62)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: item) { image = await services.thumbnails.image(for: item, size: size, scale: scale) }
        .accessibilityHidden(true)
    }
}
