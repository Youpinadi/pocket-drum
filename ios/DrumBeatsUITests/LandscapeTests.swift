import XCTest

final class LandscapeTests: XCTestCase {
    func testLandscapeFitsScreen() throws {
        let app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        let grid = app.descendants(matching: .any)["step-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.lifetime = .keepAlways; add(shot)
        XCTAssertLessThanOrEqual(grid.frame.maxY, app.windows.firstMatch.frame.maxY)
        XCUIDevice.shared.orientation = .portrait
    }
}
