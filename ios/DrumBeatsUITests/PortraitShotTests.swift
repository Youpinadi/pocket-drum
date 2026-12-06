import XCTest

/// Leaves the simulator in portrait with a screenshot of the main screen.
final class PortraitShotTests: XCTestCase {
    func testPortraitScreen() throws {
        let app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        XCTAssertTrue(app.buttons["play"].exists)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.lifetime = .keepAlways; add(shot)
    }
}
