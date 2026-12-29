import StorageCore
import SwiftUI
import TextCore

/// Tells whether the list is complete, and what it leaves out.
struct SearchStatus: View {
    let results: SearchResults?
    let problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
            } else if results?.isComplete != true {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking through the texts")
                }
            }
            ForEach(results?.notes ?? [], id: \.self) { Text($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Excerpt {
    /// The words that were found stand out.
    var styled: AttributedString {
        pieces.reduce(into: AttributedString()) { text, piece in
            var part = AttributedString(piece.text)
            if piece.isMatch {
                part.font = .footnote.bold()
                part.foregroundColor = .primary
            }
            text += part
        }
    }
}
