import Foundation

/// A picture that is ready to become part of a document.
struct PictureFile: Equatable, Sendable {
    let data: Data
    /// "png" or "jpeg".
    let kind: String
    /// In points, as large as its author wanted it.
    let width: Double
    let height: Double
}
