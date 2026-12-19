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
    XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 100))
    XCTAssertFalse(app.buttons["review"].exists)
    let result = app.buttons["result-listening"]
    XCTAssertTrue(result.waitForExistence(timeout: 6))
    saveScreen(app, "Applied")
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

extension PracticeUI {
  @MainActor func freshApp() -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES"]
    app.launch()
    XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 12))
    return app
  }
  @MainActor func saveScreen(_ app: XCUIApplication, _ name: String) {
    let att = XCTAttachment(screenshot: app.screenshot())
    att.name = name
    att.lifetime = .keepAlways
    add(att)
  }
  @MainActor func testBackAndDailyPractice() {
    let app = freshApp()
    app.buttons["start"].tap()
    app.buttons["reveal"].tap()
    app.buttons["rate-2"].tap()
    let previous = app.buttons["previous"]
    XCTAssertTrue(previous.waitForExistence(timeout: 5))
    previous.tap()
    XCTAssertTrue(app.navigationBars["Previous answers"].waitForExistence(timeout: 4))
    saveScreen(app, "Previous")
    app.buttons["Done"].tap()
    app.buttons["Close"].tap()
    XCTAssertTrue(app.buttons["history"].waitForExistence(timeout: 5))
    saveScreen(app, "Studied")
    app.tabBars.buttons["Practice"].tap()
    app.buttons["practice-today"].tap()
    let choice = app.buttons["mode-选择"]
    for _ in 0..<3 {
      if choice.isHittable && choice.frame.maxY < app.frame.maxY - 90 { break }
      app.swipeUp()
    }
    choice.tap()
    XCTAssertTrue(app.staticTexts["session"].waitForExistence(timeout: 5))
    saveScreen(app, "Choice")
  }
  @MainActor func testFocusAndCancel() {
    let app = freshApp()
    app.buttons["timer"].tap()
    XCTAssertTrue(app.buttons["begin-focus"].waitForExistence(timeout: 5))
    saveScreen(app, "Duration")
    app.buttons["begin-focus"].tap()
    app.buttons["pause-focus"].tap()
    XCTAssertEqual(app.buttons["pause-focus"].label, "Resume")
    saveScreen(app, "Focus")
    app.buttons["pause-focus"].tap()
    app.buttons["reset-focus"].tap()
    app.navigationBars.buttons["Done"].tap()
    app.buttons["settings"].tap()
    XCTAssertTrue(app.buttons["Language, English"].waitForExistence(timeout: 5))
    saveScreen(app, "Settings")
    app.buttons["Language, English"].tap()
    app.buttons["简体中文"].tap()
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.staticTexts["My Progress"].waitForExistence(timeout: 5))
  }
  @MainActor func testPlaybackControls() {
    let app = freshApp()
    app.tabBars.buttons["Library"].tap()
    app.segmentedControls.buttons["Listen"].tap()
    app.buttons["entry-audio-last-train"].tap()
    app.buttons["play"].tap()
    app.buttons["Next sentence"].tap()
    app.buttons["Next sentence"].tap()
    app.buttons["play"].tap()
    XCTAssertEqual(app.buttons["play"].value as? String, "Paused")
    app.buttons["speed"].tap()
    app.buttons["0.8×"].tap()
    XCTAssertEqual(app.buttons["play"].value as? String, "Paused")
    saveScreen(app, "Paused")
    app.buttons["play"].tap()
    XCTAssertEqual(app.buttons["play"].value as? String, "Playing")
    app.buttons["stop"].tap()
    XCTAssertEqual(app.buttons["play"].value as? String, "Stopped")
    XCTAssertTrue(app.staticTexts["position"].label.hasPrefix("1 /"))
  }
}

extension PracticeUI {
  @MainActor func testReferenceDismissal() {
    let app = freshApp()
    app.tabBars.buttons["Library"].tap()
    app.segmentedControls.buttons["Listen"].tap()
    app.buttons["entry-audio-last-train"].tap()
    app.buttons["Ask Agent"].tap()
    XCTAssertTrue(app.buttons["remove-context"].waitForExistence(timeout: 5))
    saveScreen(app, "Reference")
    app.navigationBars.buttons["Done"].tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.tabBars.buttons["Agent"].tap()
    XCTAssertTrue(app.buttons["send"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["remove-context"].exists)
    saveScreen(app, "Detached")
  }
  @MainActor func testPreserveInput() {
    let app = freshApp()
    app.tabBars.buttons["Practice"].tap()
    let dictation = app.buttons["mode-听写"]
    for _ in 0..<3 {
      if dictation.isHittable && dictation.frame.maxY < app.frame.maxY - 90 { break }
      app.swipeUp()
    }
    dictation.tap()
    let field = app.textFields["Your answer"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("incorrectzz")
    app.buttons["Check answer"].tap()
    app.buttons["Next"].tap()
    field.tap()
    field.typeText("unfinished")
    app.buttons["previous"].tap()
    XCTAssertTrue(app.staticTexts["Your answer: incorrectzz"].waitForExistence(timeout: 5))
    saveScreen(app, "Wrong")
    app.navigationBars.buttons["Done"].tap()
    XCTAssertEqual(field.value as? String, "unfinished")
    saveScreen(app, "Restored")
  }
}

extension PracticeUI {
  @MainActor func testSetupAndLanguage() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing"]
    app.launch()
    XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 12))
    saveScreen(app, "Welcome")
    app.buttons["settings"].tap()
    let voice = app.buttons["Voice, System default"]
    XCTAssertTrue(voice.waitForExistence(timeout: 5))
    voice.tap()
    XCTAssertTrue(app.buttons["System default"].firstMatch.waitForExistence(timeout: 5))
    saveScreen(app, "Voices")
    app.buttons["System default"].firstMatch.tap()
    app.buttons["Language, English"].tap()
    app.buttons["简体中文"].tap()
    app.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["学习进度"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["导入进度"].exists)
    saveScreen(app, "Chinese")
  }
}

extension PracticeUI {
  @MainActor func testNotebookRound() {
    let app = freshApp()
    app.buttons["start"].tap()
    app.buttons["Bookmark"].tap()
    app.buttons["Close"].tap()
    app.tabBars.buttons["Library"].tap()
    app.segmentedControls.buttons["Notes"].tap()
    let start = app.buttons["Practise notebook"]
    XCTAssertTrue(start.waitForExistence(timeout: 5))
    XCTAssertEqual(app.textFields.firstMatch.placeholderValue, "Search 1 entry")
    saveScreen(app, "Notebook")
    start.tap()
    XCTAssertTrue(app.buttons["reveal"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["session"].exists)
  }
}

extension PracticeUI {
  @MainActor func testImportAfterPlanEdit() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-ui-testing", "-language", "en", "-freshStart", "YES", "-sample-migration",
    ]
    app.launch()
    let daily = app.textFields["daily-words"]
    func settings() {
      XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 12))
      app.buttons["settings"].tap()
      XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
      app.swipeUp()
      XCTAssertTrue(daily.waitForExistence(timeout: 4))
    }
    settings()
    XCTAssertEqual(daily.value as? String, "10")
    daily.coordinate(withNormalizedOffset: CGVector(dx: 0.995, dy: 0.5)).tap()
    daily.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "20")
    XCTAssertEqual(daily.value as? String, "20")
    app.navigationBars.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 5))
    settings()
    XCTAssertEqual(daily.value as? String, "20")
    let load = app.buttons["import-mac"]
    for _ in 0..<4 {
      if load.isHittable { break }
      app.swipeUp()
    }
    load.tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Save"].exists)
    saveScreen(app, "Imported")
    settings()
    XCTAssertEqual(daily.value as? String, "37")
    app.navigationBars.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 5))
    settings()
    XCTAssertEqual(daily.value as? String, "37")
  }
}

extension PracticeUI {
  @MainActor func openCourse(_ recall: Bool = false) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "-ui-testing", "-language", "en", "-freshStart", "YES", "-fixture-course", "-deny-course-mic",
    ]
    if recall { app.launchArguments.append("-recall-day") }
    app.launch()
    press(app, "course")
    return app
  }
  @MainActor func press(_ app: XCUIApplication, _ key: String) {
    let e = app.descendants(matching: .any)[key].firstMatch
    guard e.waitForExistence(timeout: 6) else {
      saveScreen(app, "Missing")
      XCTFail("Missing " + key)
      return
    }
    for _ in 0..<6 where !e.isHittable {
      if e.frame.minY < app.frame.minY + 85 { app.swipeDown() } else { app.swipeUp() }
    }
    if !e.isHittable {
      saveScreen(app, "Covered")
      XCTFail("Covered " + key)
      return
    }
    e.tap()
  }
  @MainActor func sendAnswer(_ app: XCUIApplication, _ value: String) {
    press(app, "answer")
    app.descendants(matching: .any)["answer"].firstMatch.typeText(value)
    if app.keyboards.count > 0 && app.buttons["Done"].firstMatch.isHittable {
      app.buttons["Done"].firstMatch.tap()
    }
    press(app, "submit-answer")
  }
  @MainActor func testCoachJourney() {
    let app = openCourse()
    press(app, "sample-goal")
    saveScreen(app, "Goal")
    press(app, "make-course")
    XCTAssertTrue(app.buttons["dates"].waitForExistence(timeout: 5))
    saveScreen(app, "Outline")
    press(app, "dates")
    press(app, "consent")
    saveScreen(app, "Schedule")
    press(app, "accept-course")
    XCTAssertTrue(app.buttons["open-lesson"].waitForExistence(timeout: 6))
    saveScreen(app, "Course")
    press(app, "open-lesson")
    saveScreen(app, "Phrases")
    press(app, "next-step")
    XCTAssertFalse(app.buttons["choice-0"].isEnabled)
    press(app, "listen-dialogue")
    press(app, "choice-0")
    press(app, "next-step")
    saveScreen(app, "ReadCourse")
    press(app, "choice-1")
    press(app, "next-step")
    press(app, "record")
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Microphone unavailable'"))
        .firstMatch.waitForExistence(timeout: 4))
    saveScreen(app, "Speak")
    sendAnswer(app, "It save time.")
    press(app, "queue-expression")
    saveScreen(app, "Correction")
    press(app, "hint")
    sendAnswer(app, "A wheel change.")
    press(app, "finish-lesson")
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Next recall'")).firstMatch
        .waitForExistence(timeout: 5))
    saveScreen(app, "Finished")
  }
  @MainActor func testCoachRecall() {
    let app = openCourse(true)
    press(app, "recall")
    XCTAssertFalse(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'save time'")).firstMatch
        .exists)
    saveScreen(app, "Recall")
    sendAnswer(app, "The list makes shopping faster.")
    press(app, "recall-done")
    XCTAssertFalse(app.buttons["recall"].exists)
    press(app, "course-report")
    XCTAssertTrue(app.staticTexts["Independent answers"].waitForExistence(timeout: 5))
    saveScreen(app, "Evidence")
  }
}
extension PracticeUI {
  @MainActor func testAgentJourney() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES", "-tool-fixture"]
    app.launch()
    let ask = app.buttons["ask-tutor"].firstMatch
    XCTAssertTrue(ask.waitForExistence(timeout: 12))
    ask.tap()
    let field = app.descendants(matching: .any)["message"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    saveScreen(app, "Desk")
    func request(_ text: String) {
      field.tap()
      field.typeText(text)
      app.buttons["send"].tap()
    }
    func visible(_ button: XCUIElement) {
      XCTAssertTrue(button.waitForExistence(timeout: 6))
      for _ in 0..<4 {
        if button.isHittable && button.frame.maxY < app.frame.maxY - 95 { break }
        app.swipeUp()
      }
      button.tap()
    }
    request("For two weeks, 70% F1 vocabulary and 30% IELTS, then back to IELTS.")
    let undo = app.buttons["undo"]
    XCTAssertTrue(undo.waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["review"].exists)
    saveScreen(app, "Receipt")
    app.tabBars.buttons["Progress"].tap()
    let mix = app.staticTexts.containing(
      NSPredicate(format: "label CONTAINS '7 F1' AND label CONTAINS '3'")
    ).firstMatch
    XCTAssertTrue(mix.waitForExistence(timeout: 6))
    saveScreen(app, "Mix")
    app.buttons["start"].tap()
    XCTAssertTrue(app.staticTexts["pit stop"].firstMatch.waitForExistence(timeout: 6))
    saveScreen(app, "Formula")
    app.buttons["Close"].tap()
    app.tabBars.buttons["Agent"].tap()
    visible(undo)
    XCTAssertTrue(undo.waitForNonExistence(timeout: 6))
    app.tabBars.buttons["Progress"].tap()
    XCTAssertFalse(mix.exists)
    app.tabBars.buttons["Agent"].tap()
    request("Set my total vocabulary goal to 4000.")
    visible(app.buttons["review"])
    XCTAssertFalse(undo.exists)
    XCTAssertTrue(app.buttons["apply"].waitForExistence(timeout: 6))
    saveScreen(app, "Approval")
    app.buttons["apply"].tap()
    XCTAssertTrue(undo.waitForExistence(timeout: 7))
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Goal 4000'")).firstMatch
        .exists)
    saveScreen(app, "Confirmed")
  }
}
extension PracticeUI {
  @MainActor func testSituationPractice() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES", "-tool-fixture"]
    app.launch()
    XCTAssertTrue(app.tabBars.buttons["Agent"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Agent"].tap()
    let field = app.descendants(matching: .any)["message"].firstMatch
    field.tap()
    field.typeText("Teach me team callouts.")
    app.buttons["send"].tap()
    let open = app.buttons["open-drill"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 6))
    open.tap()
    let play = app.buttons["drill-listen"]
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    play.tap()
    saveScreen(app, "Callout")
    let answer = app.descendants(matching: .any)["drill-answer"].firstMatch
    answer.tap()
    answer.typeText("Two on the left.")
    app.buttons["drill-submit"].tap()
    let next = app.buttons["Practise tomorrow"]
    XCTAssertTrue(next.waitForExistence(timeout: 7))
    next.tap()
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'New situation'")).firstMatch
        .waitForExistence(timeout: 5))
    saveScreen(app, "Recheck")
  }
}
