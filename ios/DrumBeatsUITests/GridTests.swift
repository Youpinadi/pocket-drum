import XCTest

final class GridTests: XCTestCase {
    func testTapTogglesCell() throws {
        let app = XCUIApplication()
        app.launch()
        let grid = app.descendants(matching: .any)["step-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let before = app.screenshot().pngRepresentation
        // Tom row (3rd of 5), second 16th of beat 1: empty in every preset.
        let f = grid.frame
        let x = (62 + (f.width - 62) / 16 * 1.5) / f.width
        grid.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 2.5 / 5)).tap()
        sleep(1)
        let after = app.screenshot()
        let att = XCTAttachment(screenshot: after); att.lifetime = .keepAlways; add(att)
        XCTAssertNotEqual(before, after.pngRepresentation)
        XCTAssertTrue(app.buttons["arrow.uturn.backward"].isEnabled || app.buttons["Undo"].isEnabled)
    }
}
