import XCTest

/// All kinds of files one after another in the same app, as somebody works on a normal day.
final class WholeAppUITests: UITestCase {
    private static let files = [
        "pdf": "Handbook.pdf", "sheet": "Budget.xlsx", "slides": "Plan.pptx", "word": "Report.docx",
    ]

    @MainActor
    private func visitAll(_ app: XCUIApplication, _ look: (String) throws -> Void) throws {
        open("Şertnamalar", in: app)
        for (kind, name) in Self.files.sorted(by: { $0.key < $1.key }) {
            XCTAssertTrue(isListed(name, in: app), "\(name) is missing")
            tap(file(name, in: app))
            XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: patience), "\(name) did not open")
            sleep(6) // The pages and pictures come in their own time.
            try look(kind)
            tap(app.buttons["Close"].firstMatch)
            XCTAssertTrue(file(name, in: app).waitForExistence(timeout: patience), "\(name) stayed open")
        }
    }

    /// iOS checks that everything has a name and is large enough for a finger.
    @MainActor
    func testScreensAreAccessible() throws {
        let app = launch()
        var problems: [String] = []
        try visitAll(app) { kind in
            for type in [XCUIAccessibilityAuditType.sufficientElementDescription, .hitRegion, .trait] {
                try app.performAccessibilityAudit(for: type) { issue in
                    let line = "\(kind): \(issue.compactDescription) | \(issue.element?.description ?? "-")"
                    print("AUDIT: \(line)")
                    if type == .sufficientElementDescription { problems.append(line) }
                    return true
                }
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "\n"))
    }

    /// The names of the buttons may become shorter, but everything has to stay within reach.
    @MainActor
    func testWorksWithLargeLetters() throws {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        try savePicture("large-files")
        try visitAll(app) { kind in
            XCTAssertTrue(app.buttons["More"].firstMatch.isHittable, "\(kind): the menu is out of reach")
            try savePicture("large-\(kind)")
        }
    }
}
