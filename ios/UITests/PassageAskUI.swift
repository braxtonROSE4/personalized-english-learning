import XCTest

extension PracticeUI {
  @MainActor func testPassageAskJourney() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-ui-testing", "-silent-study-test", "-entry-cache-only", "-language", "en",
      "-freshStart", "YES", "-passage-fixture",
    ]
    app.launch()
    let notebook = app.tabBars.buttons["Notebook"]
    XCTAssertTrue(notebook.waitForExistence(timeout: 14))
    notebook.tap()
    press(app, "open-library")
    press(app, "shelf-type")
    press(app, "Read")
    let entry = app.buttons["entry-field-f1-read"]
    for _ in 0..<3 where !entry.exists { app.swipeUp() }
    press(app, "entry-field-f1-read")
    press(app, "Ask")
    let field = app.descendants(matching: .any)["message"].firstMatch
    let attach = app.buttons["passage-attach"]
    let remove = app.buttons["remove-context"]
    let send = app.buttons["send"]
    func reply(_ phrase: String) -> XCUIElement {
      app.descendants(matching: .any).matching(
        NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", phrase, phrase)
      ).firstMatch
    }
    XCTAssertTrue(app.buttons["passage-explain"].waitForExistence(timeout: 5))
    XCTAssertTrue(remove.exists)
    XCTAssertFalse(send.isEnabled)
    saveScreen(app, "Reading suggestions")

    press(app, "passage-quiz")
    let draft = "Ask me one question. Keep the answer hidden."
    XCTAssertEqual(field.value as? String, draft)
    XCTAssertFalse(app.buttons["easier"].isEnabled)
    XCTAssertTrue(remove.exists)
    saveScreen(app, "Quiz draft")
    press(app, "agent-close")
    press(app, "Ask")
    XCTAssertTrue(attach.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, draft)
    XCTAssertFalse(remove.exists)
    press(app, "passage-attach")
    press(app, "send")
    XCTAssertTrue(reply("Why did the driver lose two places?").waitForExistence(timeout: 6))
    XCTAssertTrue(attach.waitForExistence(timeout: 5))
    XCTAssertTrue(attach.label.contains("last reply"))
    XCTAssertFalse(remove.exists)
    saveScreen(app, "Quiz without the answer")

    field.tap()
    let answer = "He waited too long."
    field.typeText(answer)
    press(app, "passage-attach")
    XCTAssertTrue(app.buttons["passage-remove-reply"].waitForExistence(timeout: 4))
    XCTAssertEqual(field.value as? String, answer)
    saveScreen(app, "Follow-up with one reply")
    press(app, "send")
    XCTAssertTrue(reply("Two rivals passed him.").waitForExistence(timeout: 6))
    XCTAssertTrue(attach.waitForExistence(timeout: 4))
    XCTAssertFalse(remove.exists)
    XCTAssertFalse(app.buttons["review"].exists)
    saveScreen(app, "Reading feedback")

    press(app, "agent-close")
    press(app, "Ask")
    XCTAssertTrue(attach.waitForExistence(timeout: 4))
    XCTAssertTrue(reply("Two rivals passed him.").exists)
    XCTAssertFalse(send.isEnabled)
    press(app, "passage-attach")
    press(app, "passage-remove-reply")
    XCTAssertTrue(remove.exists)
    press(app, "easier")
    XCTAssertEqual(field.value as? String, "Simplify this lesson for me.")
    XCTAssertFalse(app.buttons["passage-remove-reply"].exists)
    press(app, "agent-close")
  }
}
