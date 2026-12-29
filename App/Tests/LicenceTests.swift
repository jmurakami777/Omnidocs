import Foundation
import Testing

/// GRDB, UnrarKit and UnRAR ask for their licence text in every copy of the app.
struct LicenceTests {
    @Test(arguments: ["Gwendal Roué", "minizip-ng", "Dov Frankel", "UnRAR source code may be used"])
    func appContainsTheLicence(text: String) throws {
        let url = try #require(Bundle.main.url(forResource: "THIRD-PARTY", withExtension: "md"))
        #expect(try String(contentsOf: url, encoding: .utf8).contains(text))
    }
}
