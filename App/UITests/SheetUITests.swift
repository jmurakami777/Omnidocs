import XCTest

/// Reads and changes an Excel file.
final class SheetUITests: UITestCase {
    @MainActor
    private func cell(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["cell.\(name)"].firstMatch
    }

    /// The grid describes its cells itself, because it is only a picture for iOS.
    @MainActor
    private func waitFor(_ text: String, at name: String, in app: XCUIApplication) {
        let cell = cell(name, in: app)
        // An empty cell has no value for the test.
        let isThere = waitUntil { cell.exists && cell.value as? String ?? "" == text }
        if !isThere { print("AUDIT: \(name) is not \(text) in \(app.debugDescription)") }
        XCTAssertTrue(isThere, "\(name) does not show \(text)")
    }

    @MainActor
    private func openBudget(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        open("Şertnamalar", in: app)
        open("Budget.xlsx", in: app)
        waitFor("Kagyz", at: "A2", in: app)
        return app
    }

    @MainActor
    private func goTo(_ name: String, in app: XCUIApplication) {
        tap(app.buttons["sheet.place"].firstMatch)
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        field.typeText(name)
        app.alerts.buttons["Go"].tap()
        XCTAssertTrue(waitUntil { self.cell(name, in: app).exists }, "\(name) is not on the screen")
    }

    /// The dark menu of iOS beside the finger. Its entries are not always buttons.
    @MainActor
    private func chooseInMenu(_ entry: String, in app: XCUIApplication) {
        let button = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", entry)).firstMatch
        if !button.waitForExistence(timeout: patience) { print("AUDIT: no \(entry) in \(app.debugDescription)") }
        tap(button)
    }

    /// The second touch opens the keyboard.
    @MainActor
    private func write(_ text: String, into name: String, in app: XCUIApplication) {
        goTo(name, in: app)
        tap(app.buttons["sheet.type"].firstMatch)
        XCTAssertTrue(waitUntil { app.buttons["formula.done"].firstMatch.exists }, "The cell cannot be changed")
        // The cell keeps its old text, and the cursor is at the end of it.
        let old = app.textViews["formula"].firstMatch.value as? String ?? ""
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
        tap(app.buttons["formula.done"].firstMatch)
        XCTAssertTrue(app.buttons["formula.done"].firstMatch.waitForNonExistence(timeout: patience))
    }

    @MainActor
    private func chooseMore(_ entry: String, in app: XCUIApplication) {
        tap(app.buttons["More"].firstMatch)
        tap(app.buttons[entry].firstMatch)
    }

    @MainActor
    private func reopen(in app: XCUIApplication) {
        tap(app.buttons["Close"].firstMatch)
        let button = file("Budget.xlsx", in: app)
        XCTAssertTrue(waitUntil { button.isHittable }, "The file stayed open")
        button.tap()
    }

    @MainActor
    func testCalculatesWhatIsTyped() throws {
        let app = openBudget()
        waitFor("360.00", at: "F2", in: app)
        sleep(1)
        try savePicture("sheet")
        write("5", into: "E2", in: app)
        waitFor("600.00", at: "F2", in: app)
        write("=SUM(E2:E6)", into: "E8", in: app)
        waitFor("28", at: "E8", in: app)
        try savePicture("sheet-typed")
        tap(app.buttons["sheet.undo"].firstMatch)
        waitFor("", at: "E8", in: app)
        reopen(in: app)
        waitFor("600.00", at: "F2", in: app)
    }

    @MainActor
    func testPointsAtCells() throws {
        let app = openBudget()
        goTo("E8", in: app)
        tap(app.buttons["sheet.type"].firstMatch)
        app.typeText("=")
        tap(cell("E2", in: app))
        tap(app.buttons["sign.+"].firstMatch)
        tap(cell("E3", in: app))
        sleep(1)
        try savePicture("sheet-formula")
        tap(app.buttons["formula.done"].firstMatch)
        waitFor("5", at: "E8", in: app)
    }

    @MainActor
    func testCopiesCells() throws {
        let app = openBudget()
        goTo("A3", in: app)
        cell("A3", in: app).press(forDuration: 1)
        sleep(1)
        try savePicture("sheet-menu")
        chooseInMenu("Copy", in: app)
        goTo("A7", in: app)
        cell("A7", in: app).press(forDuration: 1)
        chooseInMenu("Paste", in: app)
        waitFor("Билеты", at: "A7", in: app)
    }

    @MainActor
    func testTypesKorean() throws {
        let app = openBudget()
        write("회의록 Привет ýyl", into: "A7", in: app)
        waitFor("회의록 Привет ýyl", at: "A7", in: app)
    }

    @MainActor
    func testFormatsCells() throws {
        let app = openBudget()
        goTo("B3", in: app)
        tap(app.buttons["Bold"].firstMatch)
        tap(app.buttons["Colour of the cells"].firstMatch)
        tap(app.buttons["Pale yellow"].firstMatch)
        sleep(1)
        try savePicture("sheet-colours")
        tap(app.buttons["Colour of the cells"].firstMatch)
        tap(app.buttons["sheet.borders"].firstMatch)
        tap(app.buttons["Around"].firstMatch)
        XCTAssertTrue(waitUntil { app.buttons["Bold"].firstMatch.isSelected }, "The cell is not bold")
        sleep(1)
        try savePicture("sheet-formatted")
    }

    @MainActor
    func testFiltersAndSorts() throws {
        let app = openBudget()
        goTo("E2", in: app)
        tap(app.buttons["sheet.list"].firstMatch)
        tap(app.buttons["Sort by several columns"].firstMatch)
        XCTAssertTrue(app.navigationBars["Sort"].waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("sheet-sort")
        app.navigationBars["Sort"].buttons["Sort"].tap()
        waitFor("1", at: "E2", in: app)
        // The button is in the lower right corner of the title.
        goTo("B1", in: app)
        cell("B1", in: app).coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.6)).tap()
        XCTAssertTrue(app.navigationBars["Filter"].waitForExistence(timeout: patience))
        tap(app.buttons["Сеул"].firstMatch)
        sleep(1)
        try savePicture("sheet-filter")
        app.navigationBars["Filter"].buttons["Apply"].tap()
        XCTAssertTrue(waitUntil { !self.cell("A4", in: app).exists || !self.cell("A3", in: app).exists })
        sleep(1)
        try savePicture("sheet-filtered")
    }

    @MainActor
    func testUsesSheets() throws {
        let app = openBudget()
        tap(app.buttons["tab.Делегация"].firstMatch)
        waitFor("2165.25", at: "B3", in: app)
        try savePicture("sheet-second")
        tap(app.buttons["sheet.new"].firstMatch)
        let tabs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tab.'"))
        XCTAssertTrue(waitUntil { tabs.count == 3 }, "There is no new sheet")
        app.buttons["tab.Делегация"].firstMatch.press(forDuration: 1.2)
        tap(app.buttons["Rename"].firstMatch)
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: patience))
        app.alerts.textFields.firstMatch.typeText(" 2")
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["tab.Делегация 2"].firstMatch.waitForExistence(timeout: patience))
    }

    @MainActor
    func testFindsWords() throws {
        let app = openBudget()
        chooseMore("Find and replace", in: app)
        let field = app.textFields["search"].firstMatch
        XCTAssertTrue(waitUntil { self.hasKeyboard(field) }, "The search got no cursor")
        field.typeText("сеул")
        let status = app.staticTexts["search-status"].firstMatch
        XCTAssertTrue(waitUntil { status.label == "1 of 2" }, "The words were not found")
        sleep(1)
        try savePicture("sheet-search")
    }

    @MainActor
    func testShowsAChart() throws {
        let app = openBudget()
        goTo("A20", in: app)
        sleep(2)
        try savePicture("sheet-chart")
        let chart = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'object.'"))
            .firstMatch
        XCTAssertTrue(waitUntil { chart.exists }, "There is no chart")
        chart.tap()
        sleep(1)
        chart.tap()
        chooseInMenu("Edit chart", in: app)
        XCTAssertTrue(app.navigationBars["Chart"].waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("sheet-chart-editor")
    }

    @MainActor
    func testScrollsInDarkMode() throws {
        let app = openBudget(["-dark"])
        let grid = cell("C4", in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: patience))
        grid.press(forDuration: 0.05, thenDragTo: cell("B2", in: app))
        sleep(1)
        try savePicture("sheet-dark")
        XCTAssertTrue(cell("A1", in: app).exists, "The first row did not stay")
    }

    @MainActor
    func testMakesANewWorkbook() throws {
        let app = launch()
        tap(app.buttons["Add"].firstMatch)
        tap(app.buttons["New Excel file"].firstMatch)
        type("Hasap", in: app)
        XCTAssertTrue(waitUntil { self.cell("A1", in: app).exists }, "The new file is not open")
        write("=2^10", into: "A1", in: app)
        waitFor("1024", at: "A1", in: app)
    }
}
