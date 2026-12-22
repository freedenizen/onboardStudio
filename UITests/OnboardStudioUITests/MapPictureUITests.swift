import XCTest

// ci-shard: 4
/// J88: take the Apple Maps picture off a map saved with one (#919). No Track Map is offered a picture;
/// one that has it says where it comes from, and gives it up in one step that Undo takes back.
final class MapPictureUITests: OnboardStudioUITestCase {
    @MainActor
    func testASavedPictureIsNamedRemovedAndBroughtBack() throws {
        launch()
        testing("More Fixtures", "Open Fixture Project With a Map Picture")
        let window = app.windows["map-picture.onboardproj"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "No project with a map picture")
        let map = sidebarObject("Map")
        XCTAssertTrue(map.waitForExistence(timeout: Self.timeout), "No Track Map in the project")
        map.click()

        let picture = app.staticTexts["trackMap.background"]
        XCTAssertTrue(picture.waitForExistence(timeout: Self.timeout), "The map does not say it has a picture")
        expect(picture, toRead: "Apple Maps satellite picture")
        expect(app.staticTexts["trackMap.backgroundNote"], toContain: "comes from Apple Maps")
        let remove = app.buttons["trackMap.removeBackground"]
        reveal(remove)
        remove.click()
        XCTAssertTrue(picture.waitForNonExistence(timeout: Self.timeout), "The picture is still there")
        XCTAssertFalse(remove.exists, "A button to remove what has gone")

        menu("Edit", "Undo Remove Map Background")
        XCTAssertTrue(picture.waitForExistence(timeout: Self.timeout), "Undo did not bring the picture back")
        expect(picture, toRead: "Apple Maps satellite picture")

        // A new map in the same project has no picture and is offered none. From this window's own
        // toolbar: the blank project the app opened on has an Add Object too.
        let addObject = window.menuButtons["toolbar.addObject"]
        XCTAssertTrue(addObject.waitForExistence(timeout: Self.timeout), "No Add Object in the project's window")
        addObject.click()
        let trackMap = addObject.menus.menuItems["Track Map"]
        XCTAssertTrue(trackMap.waitForExistence(timeout: Self.timeout), "No Add Object ▸ Track Map")
        trackMap.click()
        XCTAssertTrue(
            app.popUpButtons["trackMap.colorChannel"].waitForExistence(timeout: Self.timeout), "No new map selected")
        XCTAssertTrue(picture.waitForNonExistence(timeout: Self.timeout), "A new map has something to say of a picture")
    }
}
