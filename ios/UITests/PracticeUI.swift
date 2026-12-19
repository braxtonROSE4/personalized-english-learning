import XCTest

final class PracticeUI: XCTestCase {
  @MainActor func testConversation() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else {
      throw XCTSkip("Optional live model test")
    }
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES"]
    app.launch()
    XCTAssertTrue(app.tabBars.buttons["Agent"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Agent"].tap()
    let field = app.descendants(matching: .any)["message"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText(
      "Create a short listening lesson called A day at the aquarium about sea turtles. Add three questions."
    )
    app.buttons["search"].tap()
    app.buttons["send"].tap()
    let draft = app.buttons["review"]
    guard draft.waitForExistence(timeout: 90) else {
      XCTFail("No draft")
      return
    }
    draft.tap()
    XCTAssertTrue(app.buttons["apply"].waitForExistence(timeout: 5))
    let screen = XCTAttachment(screenshot: app.screenshot())
    screen.name = "Preview"
    screen.lifetime = .keepAlways
    add(screen)
    app.buttons["apply"].tap()
    XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 8))
    let result = app.buttons["result-listening"]
    XCTAssertTrue(result.waitForExistence(timeout: 6))
    result.tap()
    XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 6))
    app.buttons["play"].tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["undo"].tap()
    XCTAssertTrue(app.buttons["undo"].waitForNonExistence(timeout: 6))
  }
  @MainActor func testWalkthrough() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES"]
    app.launch()
    func capture(_ name: String) {
      let a = XCTAttachment(screenshot: app.screenshot())
      a.name = name
      a.lifetime = .keepAlways
      add(a)
    }
    func tap(_ e: XCUIElement) {
      if !e.exists { XCTAssertTrue(e.waitForExistence(timeout: 6)) }
      e.tap()
    }
    XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 12))
    capture("Progress")
    tap(app.buttons["start"])
    tap(app.buttons["reveal"])
    capture("Study")
    tap(app.buttons["rate-3"])
    tap(app.buttons["Close"])
    tap(app.tabBars.buttons["Practice"])
    capture("Practice")
    tap(app.tabBars.buttons["Library"])
    capture("Library")
    tap(app.buttons["dictionary"])
    let lookup = app.textFields["lookup"]
    tap(lookup)
    lookup.typeText("running")
    XCTAssertTrue(app.staticTexts["run"].firstMatch.waitForExistence(timeout: 5))
    capture("Dictionary")
    tap(app.navigationBars.buttons.element(boundBy: 0))
    tap(app.segmentedControls.buttons["Listen"])
    let first = app.buttons["entry-audio-last-train"]
    tap(first)
    tap(app.buttons["play"])
    capture("Player")
    for (i, j) in [1, 2, 0].enumerated() {
      let option = app.buttons["quiz-\(i)-\(j)"]
      XCTAssertTrue(option.waitForExistence(timeout: 4))
      for _ in 0..<4 {
        if option.isHittable && option.frame.maxY < app.frame.maxY - 110 { break }
        app.swipeUp()
      }
      XCTAssertLessThan(option.frame.midY, app.frame.maxY - 85)
      option.tap()
    }
    XCTAssertTrue(app.staticTexts["3 of 3 correct"].waitForExistence(timeout: 5))
    for _ in 0..<4 {
      let toggle = app.buttons["Show transcript"]
      if toggle.isHittable && toggle.frame.minY > 120 { break }
      app.swipeDown()
    }
    tap(app.buttons["Show transcript"])
    capture("Transcript")
    tap(app.navigationBars.buttons.element(boundBy: 0))
    tap(app.tabBars.buttons["Agent"])
    capture("Agent")
  }
}
