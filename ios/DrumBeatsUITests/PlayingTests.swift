import XCTest

final class PlayingTests: XCTestCase {
    /// The genre wheel stays open and applies a genre while playback runs.
    func testGenreWheelWorksWhilePlaying() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["play"].tap()
        sleep(1)
        let genre = app.buttons["genre"]
        let before = genre.label
        genre.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 3), "genre wheel did not open while playing")
        sleep(1)
        wheel.swipeUp()
        sleep(2)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "genre"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertTrue(wheel.exists, "wheel closed while playing")
        XCTAssertNotEqual(genre.label, before, "turning the wheel did not change the genre")
        app.buttons["play"].tap()
    }

    func testBPMWheelLooksLikeGenre() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["bpm"].tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
        sleep(1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "bpm"; shot.lifetime = .keepAlways; add(shot)
    }
}
