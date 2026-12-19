import XCTest

/// Holding a tool row chip that has more than two settings opens a slider above the row. Uses FLASH, which is in
/// the default PHOTO row. Needs Glint installed with access to the camera, on a phone whose lens has a flash.
@MainActor
final class ToolRowSliderTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.frankcongson.glint")
    private var flash: XCUIElement { app.buttons["Flash"] }
    private var slider: XCUIElement { app.descendants(matching: .any)["toolRowSlider"] }

    override func setUp() async throws {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons["PHOTO"].waitForExistence(timeout: 10), "the capture mode switch")
        app.buttons["PHOTO"].tap()
        XCTAssertTrue(flash.waitForExistence(timeout: 5), "FLASH is in the default PHOTO row")
        try XCTSkipUnless(flash.isEnabled, "this lens has no flash")
        setFlash("Off")
    }

    override func tearDown() async throws {
        setFlash("Off")
        app.terminate()
    }

    private var flashValue: String { flash.value as? String ?? "" }

    /// By tapping, which steps Off, Auto, On.
    private func setFlash(_ value: String) {
        for _ in 0..<3 where flashValue != value { flash.tap() }
        XCTAssertEqual(flashValue, value)
    }

    /// A point over one of the slider's three slots, which sits above the chip with its right edge at the screen's,
    /// as FLASH is in the right-hand slots. Slots are 58 points wide. With FLASH on Off the options wrap round to
    /// keep it over the finger, so slot 2 is Off, slot 0 is Auto and slot 1 is On.
    private func slot(_ index: Int) -> XCUICoordinate {
        let screen = app.windows.firstMatch.frame
        let left = screen.maxX - 10 - 3 * 58
        let y = flash.frame.midY - 48
        let origin = app.coordinate(withNormalizedOffset: .zero)
        return origin.withOffset(CGVector(dx: left + 58 * CGFloat(index) + 29, dy: y))
    }

    func testATapStillStepsTheSettingAndOpensNothing() {
        flash.tap()
        XCTAssertEqual(flashValue, "Auto")
        XCTAssertFalse(slider.exists)
    }

    func testHoldingAndLettingGoKeepsTheSettingHoweverLongTheHold() {
        flash.press(forDuration: 1.5)
        XCTAssertEqual(flashValue, "Off", "lifting after the hold isn't a tap on the chip")
        let gone = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: gone, evaluatedWith: slider)], timeout: 2)
    }

    func testHoldingThenSlidingWithoutLiftingChoosesAStop() {
        setFlash("On")
        let start = flash.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.8, thenDragTo: slot(0))
        XCTAssertEqual(flashValue, "Off", "dragged two stops left of On")
    }

    func testSlidingLeftFromTheCurrentSettingChoosesTheOneBeforeItEvenWhenTheStopsHadToWrap() {
        let start = flash.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.8, thenDragTo: slot(1))
        XCTAssertEqual(flashValue, "On", "Off is the first setting, so the stop to its left wraps round to On")
    }
}
