import XCTest

final class MuteTests: XCTestCase {
    func testTapInstrumentNameMutesIt() throws {
        let app = XCUIApplication()
        app.launch()
        let kick = app.buttons["row-kick"]
        XCTAssertTrue(kick.waitForExistence(timeout: 5))
        kick.tap()
        XCTAssertEqual(kick.label, "Kick, muted")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.lifetime = .keepAlways; add(shot)
        kick.tap()
        XCTAssertEqual(kick.label, "Kick")
    }
}
