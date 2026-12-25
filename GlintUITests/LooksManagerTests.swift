import XCTest

/// SET's looks list on a real phone: it opens from the PHOTO page, hiding a look takes it out of the picker, and
/// moving one changes the order. The Files picker can't be driven, so importing is checked by hand. Needs Glint
/// installed with access to the camera.
@MainActor
final class LooksManagerTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.frankcongson.glint")

    override func setUp() async throws {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons["PHOTO"].waitForExistence(timeout: 10), "the capture mode switch")
        app.buttons["PHOTO"].tap()
    }

    override func tearDown() async throws {
        app.terminate()
    }

    private func openLooks() -> XCUIElement {
        app.buttons["Settings"].tap()
        let menu = app.alerts["Settings"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "SET")
        menu.buttons["Photo settings"].tap()
        let manage = menu.buttons["manageLooks"]
        XCTAssertTrue(manage.waitForExistence(timeout: 3), "the Manage looks row")
        manage.tap()
        XCTAssertTrue(menu.otherElements["lookRow-Standard"].waitForExistence(timeout: 3), "the looks list")
        return menu
    }

    func testTheListShowsEveryBuiltInLookAndNeutralCannotBeHidden() {
        let menu = openLooks()
        for name in ["Neutral", "Standard", "Muted", "Mono"] {
            XCTAssertTrue(menu.otherElements["lookRow-\(name)"].exists, "\(name) is listed")
        }
        XCTAssertFalse(menu.buttons["Hide Neutral"].isEnabled, "there is always a look to choose")
        XCTAssertTrue(menu.buttons["Hide Muted"].isEnabled)
        menu.buttons["‹ Back"].tap()
        XCTAssertTrue(menu.buttons["manageLooks"].waitForExistence(timeout: 3), "Back returns to the page")
    }

    func testTheCameraRestsBehindTheListAndComesBack() {
        let shutter = app.buttons["Take photo"]
        let menu = openLooks()
        XCTAssertFalse(shutter.isEnabled, "no photo from a paused camera")
        menu.buttons["‹ Back"].tap()
        XCTAssertTrue(shutter.isEnabled, "Back resumes the camera")
        menu.buttons["manageLooks"].tap()
        menu.buttons["Done"].tap()
        XCTAssertTrue(shutter.isEnabled, "and so does closing SET from the list")
    }

    func testHidingALookCanBeUndone() {
        let menu = openLooks()
        defer { if menu.buttons["Show Muted"].exists { menu.buttons["Show Muted"].tap() } }
        menu.buttons["Hide Muted"].tap()
        XCTAssertTrue(menu.buttons["Show Muted"].waitForExistence(timeout: 3), "Muted is now hidden")
        menu.buttons["Show Muted"].tap()
        XCTAssertTrue(menu.buttons["Hide Muted"].waitForExistence(timeout: 3), "and shown again")
    }

    func testALookMovesUpAndBack() {
        let menu = openLooks()
        let first = menu.buttons["Move Standard up"]
        XCTAssertTrue(first.isEnabled, "Standard isn't first")
        XCTAssertFalse(menu.buttons["Move Neutral up"].isEnabled, "Neutral is first")
        first.tap()
        XCTAssertFalse(menu.buttons["Move Standard up"].isEnabled, "Standard is now first")
        menu.buttons["Move Standard down"].tap()
        XCTAssertTrue(menu.buttons["Move Standard up"].isEnabled, "and back in its place")
    }
}
