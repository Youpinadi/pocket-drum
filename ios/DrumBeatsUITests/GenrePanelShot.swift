import XCTest

final class GenrePanelShot: XCTestCase {
    func testLongestGenreFits() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["genre"].tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 3))
        wheel.adjust(toPickerWheelValue: "Half-time Shuffle")
        sleep(1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.lifetime = .keepAlways; add(shot)
    }
}
