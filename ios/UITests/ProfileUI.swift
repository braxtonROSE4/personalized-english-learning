import XCTest

extension PracticeUI {
  @MainActor func testProfileJourney() {
    let app = freshApp()
    press(app, "word-menu")
    press(app, "choose-interests")
    press(app, "topic-F1")
    saveScreen(app, "AboutMe")
    press(app, "onboard-done")
    XCTAssertTrue(app.staticTexts["grip"].firstMatch.waitForExistence(timeout: 7))
    press(app, "word-menu")
    press(app, "choose-interests")
    let pages = app.segmentedControls.firstMatch
    XCTAssertTrue(pages.waitForExistence(timeout: 5))
    pages.buttons.element(boundBy: 1).tap()
    XCTAssertTrue(app.staticTexts["Reading"].firstMatch.waitForExistence(timeout: 5))
    saveScreen(app, "MyEnglish")
    pages.buttons.element(boundBy: 2).tap()
    XCTAssertTrue(app.staticTexts["Study habits"].waitForExistence(timeout: 5))
    saveScreen(app, "InkInsights")
    press(app, "profile-cancel")
  }
  @MainActor func testProfileWelcome() {
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "zh", "-silent-study-test"]
    app.launch()
    XCTAssertTrue(app.buttons["profile-cancel"].waitForExistence(timeout: 15))
    XCTAssertEqual(app.buttons["profile-cancel"].firstMatch.label, "跳过")
    XCTAssertTrue(app.staticTexts["你希望用英语做什么？"].exists)
    XCTAssertTrue(app.staticTexts["你的英语水平如何？"].exists)
    XCTAssertTrue(app.staticTexts["你对什么感兴趣？"].exists)
    XCTAssertFalse(app.segmentedControls.firstMatch.exists)
    saveScreen(app, "Welcome")
    press(app, "profile-cancel")
    XCTAssertTrue(app.buttons["word-menu"].waitForExistence(timeout: 5))
  }

  @MainActor func testProfileAdviceJourney() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-ui-testing", "-language", "en", "-silent-study-test", "-freshStart", "YES", "-backlog-demo",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["word-menu"].waitForExistence(timeout: 15))
    press(app, "word-menu")
    press(app, "choose-interests")
    app.segmentedControls.firstMatch.buttons.element(boundBy: 2).tap()
    press(app, "correct-vocabulary")
    let alert = app.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 5))
    alert.textFields.firstMatch.typeText("Practice verbs")
    alert.buttons["Apply"].tap()
    XCTAssertTrue(app.staticTexts["Practice verbs"].waitForExistence(timeout: 6))
    press(app, "onboard-done")
    press(app, "word-menu")
    press(app, "choose-interests")
    app.segmentedControls.firstMatch.buttons.element(boundBy: 2).tap()
    XCTAssertTrue(app.staticTexts["Practice verbs"].waitForExistence(timeout: 6))
    saveScreen(app, "Corrected")
    press(app, "remove-vocabulary")
    XCTAssertFalse(app.staticTexts["Practice verbs"].exists)
    press(app, "profile-practice")
    XCTAssertTrue(app.progressIndicators.firstMatch.waitForExistence(timeout: 8))
    saveScreen(app, "TargetedPractice")
  }
}
