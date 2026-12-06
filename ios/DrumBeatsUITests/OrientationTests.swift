import XCTest

final class OrientationTests: XCTestCase {
    func testBothLandscapeSides() throws {
        let app = XCUIApplication()
        app.launch()
        for (name, o) in [("left", UIDeviceOrientation.landscapeLeft), ("right", .landscapeRight)] {
            XCUIDevice.shared.orientation = o
            sleep(3)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        XCUIDevice.shared.orientation = .landscapeLeft
    }
}
