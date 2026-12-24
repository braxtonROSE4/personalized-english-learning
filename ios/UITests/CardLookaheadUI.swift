import XCTest

// Run only in a disposable simulator with a separately provisioned loopback
// service and a six-word window. No fixtures or credentials are bundled.
final class CardLookaheadUI: XCTestCase {
  @MainActor func testFastCardPictures() throws {
    guard ProcessInfo.processInfo.environment["RUN_CARD_WINDOW"] == "1" else {
      throw XCTSkip("Requires the local picture latency fixture")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-entry-window", "-entry-cache-only", "-silent-study-test",
      "-language", "zh", "-freshStart", "YES", "-useCardServer", "YES",
      "-wordPictureServer", "http://127.0.0.1:8784"]
    app.launch()
    let image = app.buttons["open-scene"].firstMatch
    for (index, word) in ["chicane","grip","ablation","workflow","workspace","resolution"].enumerated() {
      let title = app.staticTexts[word].firstMatch
      if index == 0 {
        XCTAssertTrue(title.waitForExistence(timeout: 10), word)
        XCTAssertTrue(image.waitForExistence(timeout: 8), word)
      } else {
        XCTAssertTrue(title.exists, word)
        XCTAssertTrue(image.exists, word)
      }
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = word
      shot.lifetime = .keepAlways
      add(shot)
      if index == 5 { break }
      app.buttons["home-meaning"].tap()
      let rate = app.buttons["home-rate-3"]
      XCTAssertTrue(rate.waitForExistence(timeout: 3))
      rate.tap()
    }
  }
}
