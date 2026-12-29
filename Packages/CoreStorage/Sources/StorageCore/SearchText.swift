import Foundation

public enum SearchText {
    /// The form in which texts are compared: case, accents and full-width letters do not matter,
    /// so "turkmence" finds "Türkmençe". Index and query must both go through this function.
    public static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .precomposedStringWithCanonicalMapping
    }
}
