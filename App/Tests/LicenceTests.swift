import Foundation
import Testing

/// The licences ask for their text in every copy of the app.
struct LicenceTests {
    @Test(arguments: [
        "Gwendal Roué", "minizip-ng", "UnRAR source code may be used", "Jay Berkenbilt", "Thomas Zoechling",
        "Marijn Haverbeke",
    ])
    func appContainsTheLicence(text: String) throws {
        let url = try #require(Bundle.main.url(forResource: "THIRD-PARTY", withExtension: "md"))
        #expect(try String(contentsOf: url, encoding: .utf8).contains(text))
    }
}
