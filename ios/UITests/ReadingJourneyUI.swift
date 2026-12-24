import XCTest

extension PracticeUI {
  @MainActor private func openReader(_ type: String, entry: String) -> XCUIApplication {
    let app = freshApp()
    app.tabBars.buttons["Notebook"].tap()
    press(app, "open-library")
    press(app, "shelf-type")
    press(app, type)
    press(app, entry)
    XCTAssertTrue(app.staticTexts["reader-status"].waitForExistence(timeout: 5))
    return app
  }

  @MainActor func testReaderParagraphReturn() {
    let entry = "entry-2026-12-15-browser-harness"
    let app = openReader("Read", entry: entry)
    let state = app.staticTexts["reader-status"]
    XCTAssertTrue(state.label.contains("Paragraph 1"))
    for _ in 0..<4 where state.label.contains("Paragraph 1") { app.swipeUp(velocity: .slow) }
    let progress = state.label
    XCTAssertTrue(progress.contains("Paragraph 2") || progress.contains("Paragraph 3"))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    press(app, entry)
    XCTAssertTrue(state.waitForExistence(timeout: 5))
    XCTAssertEqual(state.label, progress)
    XCTAssertLessThan(state.frame.maxY, app.navigationBars.firstMatch.frame.maxY + 10)
    saveScreen(app, "ReadingParagraphReturn")
  }

  @MainActor func testReaderQuizJourney() {
    let entry = "entry-2026-12-15-browser-harness"
    let app = openReader("Read", entry: entry)
    let state = app.staticTexts["reader-status"]
    let quiz = app.buttons["reader-quiz"]
    XCTAssertTrue(state.label.contains("0/3"))
    saveScreen(app, "ReadingStart")
    press(app, "reader-mark")
    XCTAssertTrue(state.label.contains("Read"))
    XCTAssertTrue(state.label.contains("0/3"))
    XCTAssertFalse(app.buttons["reader-exit"].exists)
    quiz.tap()
    XCTAssertTrue(app.buttons["quiz-0-0"].isHittable)
    app.buttons["quiz-0-0"].tap()
    XCTAssertTrue(quiz.label.contains("1/3"))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(app.buttons[entry].waitForExistence(timeout: 5))
    saveScreen(app, "ReadingShelf")
    press(app, entry)
    XCTAssertTrue(state.waitForExistence(timeout: 5))
    XCTAssertTrue(state.label.contains("1/3"))
    quiz.tap()
    XCTAssertTrue(app.buttons["quiz-1-0"].isHittable)
    saveScreen(app, "ReadingQuizResume")
    app.buttons["quiz-1-0"].tap()
    XCTAssertTrue(quiz.label.contains("2/3"))
    quiz.tap()
    XCTAssertTrue(app.buttons["quiz-2-2"].isHittable)
    app.buttons["quiz-2-2"].tap()
    XCTAssertEqual(quiz.label, "Results")
    quiz.tap()
    XCTAssertTrue(app.staticTexts["2 of 3 correct"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["reader-exit"].isHittable)
    saveScreen(app, "ReadingResult")
    press(app, "reader-exit")
    XCTAssertTrue(app.buttons[entry].waitForExistence(timeout: 5))
  }

  @MainActor func testListeningResumeJourney() {
    let entry = "entry-audio-last-train"
    let app = openReader("Listen", entry: entry)
    let position = app.staticTexts["position"]
    press(app, "Next sentence")
    press(app, "Next sentence")
    XCTAssertTrue(position.label.hasPrefix("3 /"))
    press(app, "Ask")
    press(app, "agent-close")
    XCTAssertTrue(position.waitForExistence(timeout: 5))
    XCTAssertTrue(position.label.hasPrefix("3 /"))
    XCUIDevice.shared.press(.home)
    app.activate()
    XCTAssertTrue(position.waitForExistence(timeout: 5))
    XCTAssertTrue(position.label.hasPrefix("3 /"))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    press(app, entry)
    XCTAssertTrue(position.waitForExistence(timeout: 5))
    XCTAssertTrue(position.label.hasPrefix("3 /"))
    saveScreen(app, "ListeningResume")
    press(app, "play")
    XCTAssertTrue(position.label.hasPrefix("3 /"))
    press(app, "stop")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    press(app, entry)
    XCTAssertTrue(position.waitForExistence(timeout: 5))
    XCTAssertTrue(position.label.hasPrefix("1 /"))
  }
}
