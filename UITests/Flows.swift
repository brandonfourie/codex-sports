import XCTest

final class Flows: XCTestCase {
  @MainActor func testTabsAndSettings() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-AppleInterfaceStyle", "Dark", "-UIPreferredContentSizeCategoryName",
      "UICTContentSizeCategoryAccessibilityL",
    ]
    app.launch()
    if app.buttons["Skip"].waitForExistence(timeout: 5) { app.buttons["Skip"].tap() }
    XCTAssertTrue(app.tabBars.buttons["For You"].waitForExistence(timeout: 8))
    for tab in ["Recommended", "Explore", "Following", "For You"] { app.tabBars.buttons[tab].tap() }
    app.buttons["Settings"].firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
  }
}
