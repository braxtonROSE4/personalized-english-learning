import XCTest

final class PracticeUI: XCTestCase {
  @MainActor func testConversation() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else {
      throw XCTSkip("Optional live model test")
    }
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES"]
    app.launch()
    XCTAssertTrue(app.buttons["global-agent"].waitForExistence(timeout: 10))
    app.buttons["global-agent"].tap()
    let field = app.descendants(matching: .any)["message"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText(
      "Create a short listening lesson called A day at the aquarium about sea turtles with sources. Add three questions."
    )
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    saveScreen(app, "Composing")
    app.buttons["agent-tools"].tap()
    XCTAssertFalse(app.buttons["search"].exists)
    app.buttons["send"].tap()
    XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 100))
    XCTAssertFalse(app.buttons["review"].exists)
    let result = app.buttons["result-listening"]
    XCTAssertTrue(result.waitForExistence(timeout: 6))
    XCTAssertFalse(app.tabBars.firstMatch.exists)
    saveScreen(app, "Applied")
    app.swipeDown()
    XCTAssertFalse(app.tabBars.firstMatch.exists)
    saveScreen(app, "SourcesInChat")
    app.swipeUp()
    XCTAssertFalse(app.tabBars.firstMatch.exists)
    result.tap()
    XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.tabBars.firstMatch.exists)
    saveScreen(app, "GeneratedAudio")
    app.buttons["play"].tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(app.buttons["agent-close"].waitForExistence(timeout: 4))
    XCTAssertFalse(app.tabBars.firstMatch.exists)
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
    XCTAssertTrue(app.buttons["word-menu"].waitForExistence(timeout: 12))
    capture("Vocabulary")
    startNewWords(app)
    tap(app.buttons["reveal"])
    capture("Study")
    tap(app.buttons["rate-3"])
    tap(app.buttons["Close"])
    press(app, "practice-back")
    capture("Practice")
    tap(app.tabBars.buttons["Notebook"])
    press(app, "open-library")
    capture("Library")
    tap(app.buttons["shelf-search"])
    tap(app.buttons["dictionary"])
    let lookup = app.textFields["lookup"]
    tap(lookup)
    lookup.typeText("running")
    XCTAssertTrue(app.staticTexts["run"].firstMatch.waitForExistence(timeout: 5))
    capture("Dictionary")
    tap(app.navigationBars.buttons.element(boundBy: 0))
    tap(app.buttons["shelf-type"])
    tap(app.buttons["Listen"])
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
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout:4))
    tap(app.tabBars.buttons["Vocabulary"])
    press(app, "open-progress")
    capture("Progress")
    press(app,"subpage-back")
    tap(app.buttons["global-agent"])
    capture("Agent")
  }
}

extension PracticeUI {
  @MainActor func freshApp(silent: Bool = true) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES"]
    if silent { app.launchArguments.append("-silent-study-test") }
    app.launch()
    XCTAssertTrue(app.buttons["word-menu"].waitForExistence(timeout: 12))
    return app
  }
  @MainActor func saveScreen(_ app: XCUIApplication, _ name: String) {
    let att = XCTAttachment(screenshot: app.screenshot())
    att.name = name
    att.lifetime = .keepAlways
    add(att)
  }
  @MainActor private func startNewWords(_ app: XCUIApplication) {
    app.tabBars.buttons["Practice"].tap()
    press(app, "practice-free")
    press(app, "practice-new")
  }
  @MainActor func testBackAndDailyPractice() {
    let app = freshApp()
    startNewWords(app)
    app.buttons["reveal"].tap()
    app.buttons["rate-2"].tap()
    let previous = app.buttons["previous"]
    XCTAssertTrue(previous.waitForExistence(timeout: 5))
    previous.tap()
    XCTAssertTrue(app.navigationBars["Previous answers"].waitForExistence(timeout: 4))
    saveScreen(app, "Previous")
    app.buttons["Done"].tap()
    app.buttons["Close"].tap()
    press(app, "practice-back")
    app.tabBars.buttons["Vocabulary"].tap()
    XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout: 5))
    saveScreen(app, "Studied")
    app.tabBars.buttons["Practice"].tap()
    press(app,"practice-free")
    press(app,"practice-today")
    let choice = app.buttons["mode-选择"]
    for _ in 0..<3 {
      if choice.isHittable && choice.frame.maxY < app.frame.maxY - 90 { break }
      app.swipeUp()
    }
    choice.tap()
    XCTAssertTrue(app.staticTexts["session"].waitForExistence(timeout: 5))
    saveScreen(app, "Choice")
  }
  @MainActor private func checkWordsMenu(_ app: XCUIApplication) {
    press(app, "word-menu")
    XCTAssertTrue(app.buttons["study-day"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["listen-first"].exists)
    XCTAssertTrue(app.buttons["settings"].exists)
    for entry in ["timer", "start", "Focus timer", "Start a round", "专注计时", "开始整组练习"] {
      XCTAssertFalse(app.buttons[entry].exists, entry)
    }
    saveScreen(app, "WordsMenu")
  }
  @MainActor func testChineseWordsMenu() {
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-silent-study-test", "-language", "zh",
      "-freshStart", "YES", "-backlog-demo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
    app.launch()
    checkWordsMenu(app)
    XCTAssertTrue(app.buttons["menu-due"].label.contains("复习到期词汇"))
  }
  @MainActor func testWordsMenuAndCancel() {
    let app = freshApp()
    checkWordsMenu(app)
    app.buttons["settings"].tap()
    XCTAssertTrue(app.buttons["Language, English"].waitForExistence(timeout: 5))
    saveScreen(app, "Settings")
    app.buttons["Language, English"].tap()
    app.buttons["简体中文"].tap()
    app.buttons["Cancel"].tap()
    press(app, "open-progress")
    XCTAssertTrue(app.staticTexts["Progress"].waitForExistence(timeout: 5))
  }
  @MainActor func testPlaybackControls() {
    let app = freshApp(silent: false)
    app.tabBars.buttons["Notebook"].tap()
    press(app, "open-library")
    app.buttons["shelf-type"].tap()
    app.buttons["Listen"].tap()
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
    app.tabBars.buttons["Notebook"].tap()
    press(app, "open-library")
    app.buttons["shelf-type"].tap()
    app.buttons["Listen"].tap()
    app.buttons["entry-audio-last-train"].tap()
    app.buttons["Ask"].tap()
    XCTAssertTrue(app.buttons["remove-context"].waitForExistence(timeout: 5))
    saveScreen(app, "Reference")
    app.buttons["agent-close"].tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.tabBars.buttons["Vocabulary"].tap()
    app.buttons["global-agent"].tap()
    XCTAssertTrue(app.buttons["send"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["remove-context"].exists)
    saveScreen(app, "Detached")
  }
  @MainActor func testPreserveInput() {
    let app = freshApp()
    app.tabBars.buttons["Practice"].tap()
    press(app,"practice-free")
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
    // A first launch opens the profile page over the home screen.
    press(app, "onboard-done")
    press(app,"word-menu")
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
    // Import progress sits in the home menu, which closes when Settings opens.
    press(app, "word-menu")
    XCTAssertTrue(app.buttons["导入进度"].waitForExistence(timeout: 5))
    saveScreen(app, "Chinese")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).tap()
    press(app, "open-progress")
    XCTAssertTrue(app.staticTexts["进度"].waitForExistence(timeout: 6))
  }
}

extension PracticeUI {
  @MainActor func testNotebookRound() {
    let app = freshApp()
    startNewWords(app)
    app.buttons["Bookmark"].tap()
    app.buttons["Close"].tap()
    app.tabBars.buttons["Notebook"].tap()
    let start = app.buttons["notebook-practice"]
    XCTAssertTrue(start.waitForExistence(timeout: 5))
    XCTAssertEqual(app.textFields["notebook-search"].placeholderValue, "Search words and sentences")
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
      press(app, "word-menu")
      XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 12))
      app.buttons["settings"].tap()
      XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
      app.swipeUp()
      XCTAssertTrue(daily.waitForExistence(timeout: 4))
    }
    settings()
    let reviews = app.textFields["daily-reviews"]
    XCTAssertEqual(reviews.value as? String, "120")
    reviews.coordinate(withNormalizedOffset: CGVector(dx: 0.995, dy: 0.5)).tap()
    reviews.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "75")
    XCTAssertEqual(daily.value as? String, "10")
    daily.coordinate(withNormalizedOffset: CGVector(dx: 0.995, dy: 0.5)).tap()
    daily.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "20")
    XCTAssertEqual(daily.value as? String, "20")
    app.navigationBars.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 5))
    settings()
    XCTAssertEqual(daily.value as? String, "20")
    XCTAssertEqual(reviews.value as? String, "75")
    saveScreen(app, "IndependentLimits")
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
    press(app, "open-progress")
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
    let done = app.buttons["finish-typing"]
    XCTAssertTrue(done.waitForExistence(timeout: 4))
    done.tap()
    XCTAssertTrue(done.waitForNonExistence(timeout: 4))
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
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
    let ask = app.buttons["global-agent"].firstMatch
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
    XCTAssertFalse(app.buttons["use-question"].exists)
    saveScreen(app, "Receipt")
    app.buttons["agent-close"].tap()
    press(app, "open-progress")
    app.buttons["global-agent"].tap()
    XCTAssertTrue(undo.waitForExistence(timeout: 6))
    let hint = app.buttons["use-question"]
    XCTAssertTrue(hint.waitForExistence(timeout: 5))
    XCTAssertTrue(hint.label.contains("Progress"))
    XCTAssertTrue(hint.isHittable)
    saveScreen(app, "SharedProgress")
    app.buttons["agent-close"].tap()
    press(app,"subpage-back")
    app.tabBars.buttons.element(boundBy:1).tap()
    press(app,"practice-free")
    press(app,"word-more")
    let mix = app.staticTexts.containing(
      NSPredicate(format: "label CONTAINS '7 F1' AND label CONTAINS '3'")
    ).firstMatch
    XCTAssertTrue(mix.waitForExistence(timeout: 6))
    saveScreen(app, "Mix")
    press(app, "practice-new")
    XCTAssertTrue(app.staticTexts["pit stop"].firstMatch.waitForExistence(timeout: 6))
    saveScreen(app, "Formula")
    app.buttons["Close"].tap()
    app.tabBars.buttons["Vocabulary"].tap()
    press(app, "open-progress")
    app.buttons["global-agent"].tap()
    visible(undo)
    XCTAssertTrue(undo.waitForNonExistence(timeout: 6))
    app.buttons["agent-close"].tap()
    press(app,"subpage-back")
    XCTAssertFalse(mix.exists)
    app.buttons["global-agent"].tap()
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
    XCTAssertTrue(app.buttons["global-agent"].waitForExistence(timeout: 10))
    app.buttons["global-agent"].tap()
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

extension PracticeUI {
  @MainActor func testEditorialTour() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES"]
    app.launch()
    press(app,"word-menu")
    press(app,"choose-interests")
    press(app, "topic-F1")
    saveScreen(app, "Interests")
    press(app, "onboard-done")
    XCTAssertTrue(app.buttons["word-menu"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["grip"].firstMatch.exists)
    saveScreen(app, "F1Today")
    app.tabBars.buttons.element(boundBy:1).tap()
    press(app,"practice-free")
    press(app,"word-more")
    press(app, "today-read")
    XCTAssertTrue(app.staticTexts["One lap too late"].waitForExistence(timeout: 6))
    saveScreen(app, "F1Reading")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    press(app, "today-listen")
    XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 6))
    saveScreen(app, "F1Listening")
    press(app, "dictation-start")
    press(app, "dictation-play")
    saveScreen(app, "Dictation")
    let input = app.descendants(matching: .any)["dictation-input"].firstMatch
    input.tap()
    input.typeText("Plan a stop.")
    press(app, "dictation-check")
    XCTAssertTrue(
      app.descendants(matching: .any)["dictation-result"].firstMatch.waitForExistence(timeout: 5))
    saveScreen(app, "DictationResult")
  }
  @MainActor func testRaceGallery() {
    let app = freshApp()
    app.tabBars.buttons["Notebook"].tap()
    press(app, "open-library")
    press(app, "shelf-topic")
    press(app, "race-week")
    let ids = ["max", "red", "papaya", "silver"]
    XCTAssertTrue(app.buttons["story-field-gp-max"].waitForExistence(timeout: 6))
    saveScreen(app, "RaceDay")
    for id in ids {
      press(app, "story-field-gp-" + id)
      let author = app.links.containing(NSPredicate(format: "label CONTAINS 'CC BY'")).firstMatch
      XCTAssertTrue(author.waitForExistence(timeout: 6))
      let caption = author.label
      XCTAssertTrue(
        caption.contains(
          [
            "max": "Max Verstappen", "red": "RB22", "papaya": "Oscar Piastri", "silver": "Mercedes",
          ][id]!))
      saveScreen(app, "Race-" + id)
      app.navigationBars.buttons.element(boundBy: 0).tap()
    }
    press(app, "race-credits")
    XCTAssertTrue(app.navigationBars["Photo sources"].waitForExistence(timeout: 5))
    saveScreen(app, "Sources")
  }
  @MainActor func testProfileAndPhotos() {
    let app = freshApp()
    press(app, "word-menu")
    press(app, "settings")
    press(app, "profile")
    press(app, "topic-Product design")
    saveScreen(app, "Profile")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    let toggle = app.switches["auto-photos"].firstMatch
    for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
    XCTAssertTrue(toggle.waitForExistence(timeout: 4))
    XCTAssertEqual(toggle.value as? String, "0")
    saveScreen(app, "PhotoSettings")
    app.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["prototype"].firstMatch.waitForExistence(timeout: 7))
    saveScreen(app, "DesignToday")
  }
}

extension PracticeUI {
  @MainActor func testLivePhotoJourney() throws {
    guard ProcessInfo.processInfo.environment["RUN_PHOTO_SEARCH"] == "1" else {
      throw XCTSkip("Requires public Wikimedia network access")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES", "-trace-photo"]
    app.launch()
    press(app,"word-menu")
    press(app,"settings")
    revealPhotoSettings(app)
    let toggle = app.switches["auto-photos"].firstMatch
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
    XCTAssertEqual(toggle.value as? String, "1")
    app.buttons["Save"].tap()
    press(app,"word-menu")
    press(app,"choose-interests")
    let field = app.descendants(matching: .any)["interest-input"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 6))
    field.tap()
    field.typeText("McLaren")
    app.swipeUp()
    press(app, "onboard-done")
    XCTAssertTrue(app.staticTexts["grip"].firstMatch.waitForExistence(timeout: 7))
    app.tabBars.buttons.element(boundBy:1).tap()
    press(app,"practice-free")
    press(app,"word-more")
    press(app, "today-read")
    let credit = app.links.containing(NSPredicate(format: "label CONTAINS 'CC BY'")).firstMatch
    XCTAssertTrue(credit.waitForExistence(timeout: 5))
    let ready = NSPredicate(
      format: "label CONTAINS[c] 'McLaren' AND NOT (label CONTAINS[c] 'Zandvoort')")
    let imported = expectation(for: ready, evaluatedWith: credit)
    wait(for: [imported], timeout: 55)
    print("Reader photographic credit", credit.label)
    XCTAssertTrue(credit.label.contains("McLaren"))
    saveScreen(app, "LiveMcLaren")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    saveScreen(app, "LiveToday")
    // Restart offline with only the disk cache, no in-memory images.
    app.terminate()
    app.launchArguments.append("-offline-photos")
    app.launch()
    press(app,"word-menu")
    press(app,"settings")
    revealPhotoSettings(app)
    let auto = app.switches["auto-photos"].firstMatch
    auto.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
    app.buttons["Save"].tap()
    press(app,"word-menu")
    press(app,"choose-interests")
    field.tap()
    field.typeText("McLaren")
    app.swipeUp()
    press(app, "onboard-done")
    app.tabBars.buttons.element(boundBy:1).tap()
    press(app,"practice-free")
    press(app,"word-more")
    press(app, "today-read")
    XCTAssertTrue(credit.waitForExistence(timeout: 6))
    XCTAssertTrue(credit.label.contains("McLaren"))
    XCTAssertFalse(credit.label.contains("Zandvoort"))
    saveScreen(app, "CachedMcLaren")
    press(app, "photo-actions")
    let hide = app.buttons["Don’t show this photo again"].firstMatch
    XCTAssertTrue(hide.waitForExistence(timeout: 4))
    hide.tap()
    let restored = expectation(
      for: NSPredicate(format: "label CONTAINS 'Zandvoort'"), evaluatedWith: credit)
    wait(for: [restored], timeout: 6)
    XCTAssertTrue(credit.label.contains("Zandvoort"))
    saveScreen(app, "OfflineMcLaren")
  }
}

extension PracticeUI {
  @MainActor func testGlobalAgent() {
    let app = freshApp()
    let tabs = app.tabBars.buttons
    let pages = ["Vocabulary", "Practice", "Live Chat", "Notebook"]
    XCTAssertEqual(tabs.allElementsBoundByIndex.map(\.label), pages)
    XCTAssertTrue(tabs["Vocabulary"].isSelected)
    let orb = app.buttons["global-agent"]
    let suggestion = app.buttons["use-question"]
    let close = app.buttons["agent-close"]
    for page in pages {
      if page != "Vocabulary" { tabs[page].tap() }
      XCTAssertTrue(tabs[page].isSelected)
      XCTAssertTrue(orb.isHittable)
      saveScreen(app, "Nav" + page.replacingOccurrences(of:" ",with:""))
      let top = orb.frame.midY
      app.swipeUp()
      XCTAssertTrue(orb.isHittable)
      XCTAssertEqual(orb.frame.midY, top, accuracy: 2)
      orb.tap()
      XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
      XCTAssertTrue(suggestion.label.contains(page), suggestion.label)
      XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
      saveScreen(app, "Agent" + page.replacingOccurrences(of:" ",with:""))
      close.tap()
      XCTAssertTrue(orb.waitForExistence(timeout: 5))
      XCTAssertTrue(tabs[page].isSelected)
      saveScreen(app, "Back" + page.replacingOccurrences(of:" ",with:""))
    }
    orb.tap()
    suggestion.tap()
    let field = app.descendants(matching: .any)["message"].firstMatch
    let grant = app.buttons["Share review words once"]
    app.buttons["agent-tools"].tap()
    grant.tap()
    XCTAssertFalse(app.buttons["search"].exists)
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    XCTAssertEqual(grant.value as? String, "On")
    saveScreen(app,"MessageTools")
    XCTAssertFalse(app.textFields["keywords"].exists)
    let draft = field.value as? String
    XCTAssertTrue(draft?.contains("notes") == true, draft ?? "")
    close.tap()
    tabs["Vocabulary"].tap()
    orb.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, draft)
    app.buttons["agent-tools"].tap()
    XCTAssertEqual(grant.value as? String, "Off")
    XCTAssertFalse(app.textFields["keywords"].exists)
    XCTAssertFalse(suggestion.exists)
    close.tap()
    app.terminate()
    app.launch()
    XCTAssertTrue(orb.waitForExistence(timeout: 12))
    XCTAssertTrue(tabs["Vocabulary"].isSelected)
  }
}

extension PracticeUI {
  @MainActor func testVocabularyActionsAboveTabs() {
    let app = freshApp()
    let tabs = app.tabBars.firstMatch
    let reveal = app.buttons["home-meaning"]
    XCTAssertTrue(tabs.waitForExistence(timeout: 4))
    let original = reveal.frame.midY
    for rating in [2, 1, 3] {
      XCTAssertTrue(reveal.waitForExistence(timeout: 5))
      XCTAssertTrue(reveal.isHittable)
      XCTAssertEqual(reveal.frame.midY, original, accuracy: 3)
      saveScreen(app, "Word\(rating)")
      reveal.tap()
      let middle = app.buttons["home-rate-2"]
      XCTAssertTrue(middle.waitForExistence(timeout: 4))
      saveScreen(app, "Ratings\(rating)")
      for n in 1...3 {
        let button = app.buttons["home-rate-\(n)"]
        let gap = tabs.frame.minY - button.frame.maxY
        print("Rating to tab gap", gap, "reveal center", original, "rating center", button.frame.midY)
        XCTAssertTrue(button.isHittable)
        XCTAssertGreaterThanOrEqual(gap, 0)
        XCTAssertLessThanOrEqual(gap, 34)
        XCTAssertEqual(button.frame.midY, original, accuracy: 3)
      }
      app.buttons["home-rate-\(rating)"].tap()
    }
    startNewWords(app)
    XCTAssertTrue(app.buttons["reveal"].waitForExistence(timeout: 4))
  }
  @MainActor func testInkReturn() {
    let app = freshApp()
    let ink = app.buttons["global-agent"]
    let back = app.buttons["agent-close"]
    let field = app.descendants(matching: .any)["message"].firstMatch
    saveScreen(app, "Home")
    app.buttons["home-meaning"].tap()
    XCTAssertTrue(app.buttons["home-rate-2"].waitForExistence(timeout: 4))
    saveScreen(app, "Meaning")
    ink.tap()
    XCTAssertTrue(back.waitForExistence(timeout: 5))
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    saveScreen(app, "Ink")
    field.tap()
    field.typeText("What does this mean?")
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    saveScreen(app, "Draft")
    back.tap()
    XCTAssertTrue(app.buttons["home-rate-2"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.tabBars.buttons["Vocabulary"].isSelected)
    saveScreen(app, "BackMeaning")
    app.buttons["home-rate-2"].tap()
    XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout: 5))
    app.tabBars.buttons["Practice"].tap()
    saveScreen(app, "Practice")
    press(app,"practice-free")
    press(app, "skill-reading")
    saveScreen(app, "Reading")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.tabBars.buttons["Notebook"].tap()
    press(app, "open-library")
    saveScreen(app, "Library")
    app.buttons["shelf-type"].tap()
    app.buttons["Listen"].tap()
    press(app, "entry-audio-last-train")
    saveScreen(app, "Listening")
    press(app, "Ask")
    XCTAssertTrue(app.buttons["remove-context"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    XCTAssertFalse((field.value as? String ?? "").contains("What does this mean?"))
    app.buttons["easier"].tap()
    saveScreen(app, "MaterialAsk")
    back.tap()
    XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertEqual(app.buttons["shelf-type"].label, "Listen")
    app.tabBars.buttons["Vocabulary"].tap()
    app.swipeDown()
    press(app,"open-progress")
    saveScreen(app, "Progress")
    ink.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "What does this mean?")
    back.tap()
    XCTAssertTrue(app.buttons["subpage-back"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.tabBars.buttons["Vocabulary"].isSelected)
  }
  @MainActor func testInkLive() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else {
      throw XCTSkip("Explicit live opt-in required")
    }
    let app = freshApp()
    press(app, "global-agent")
    press(app, "suggest-time")
    press(app, "send")
    let undo = app.buttons["undo"]
    XCTAssertTrue(undo.waitForExistence(timeout: 95))
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    saveScreen(app, "RealMinutes")
    press(app, "agent-close")
    XCTAssertTrue(app.tabBars.buttons["Vocabulary"].waitForExistence(timeout: 5))
    app.tabBars.buttons["Practice"].tap()
    press(app, "global-agent")
    press(app, "undo")
    XCTAssertTrue(undo.waitForNonExistence(timeout: 6))
    saveScreen(app, "RealUndo")
    press(app, "adjust-plan")
    saveScreen(app, "Adjust")
    press(app, "course")
    press(app, "sample-goal")
    press(app, "make-course")
    XCTAssertTrue(app.buttons["dates"].waitForExistence(timeout: 110))
    saveScreen(app, "RealPlan")
    press(app, "dates")
    press(app, "consent")
    saveScreen(app, "RealDates")
    press(app, "accept-course")
    XCTAssertTrue(app.buttons["open-lesson"].waitForExistence(timeout: 110))
    saveScreen(app, "RealCourse")
    press(app, "open-lesson")
    saveScreen(app, "RealLesson")
    press(app, "next-step")
    XCTAssertFalse(app.buttons["choice-0"].isEnabled)
    press(app, "listen-dialogue")
    saveScreen(app, "RealListen")
    press(app, "choice-0")
    press(app, "next-step")
    saveScreen(app, "RealRead")
    press(app, "choice-1")
    press(app, "next-step")
    saveScreen(app, "RealTurn")
    sendAnswer(app, "Our tool help developers fix problems faster.")
    XCTAssertTrue(app.buttons["Exclude incorrect feedback"].waitForExistence(timeout: 65))
    XCTAssertTrue(app.buttons["lesson-time"].waitForExistence(timeout: 4))
    saveScreen(app, "RealFeedback")
    sendAnswer(app, "It shows which line caused the error and gives the team a test to run.")
    XCTAssertTrue(app.buttons["finish-lesson"].waitForExistence(timeout: 65))
    saveScreen(app, "RealReflection")
    press(app, "finish-lesson")
    XCTAssertTrue(app.buttons["open-lesson"].waitForNonExistence(timeout: 8))
    saveScreen(app, "RealFinish")
  }
}

extension PracticeUI {
  @MainActor func testInkEditors() {
    let app = freshApp()
    press(app, "global-agent")
    press(app, "adjust-plan")
    XCTAssertTrue(app.buttons["edit-goal"].waitForExistence(timeout: 5))
    saveScreen(app, "Editors")
    for key in ["mix", "goal", "time"] {
      press(app, "edit-" + key)
      XCTAssertTrue(app.buttons["review-in-ink"].waitForExistence(timeout: 5))
      if key == "goal" {
        app.buttons["choice-4500"].tap()
        saveScreen(app, "Goals")
        app.buttons["Finish by"].tap()
        saveScreen(app, "Deadline")
      }
      if key == "time" {
        press(app, "choice-10")
        saveScreen(app, "Time")
        press(app, "review-in-ink")
      } else {
        if key == "mix" { saveScreen(app, "Mix") }
        app.navigationBars.buttons.element(boundBy: 0).tap()
      }
    }
    let field = app.descendants(matching: .any)["message"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertTrue((field.value as? String ?? "").contains("10 minutes"))
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    saveScreen(app, "PreviewTime")
    press(app, "agent-close")
    XCTAssertTrue(app.tabBars.buttons["Vocabulary"].waitForExistence(timeout: 5))
  }
}

extension PracticeUI {
  @MainActor func testInkInRound() {
    let app = freshApp()
    startNewWords(app)
    press(app, "reveal")
    press(app, "Ask")
    XCTAssertTrue(app.buttons["remove-context"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    saveScreen(app, "WordQuestion")
    press(app, "agent-close")
    XCTAssertTrue(app.buttons["rate-2"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.staticTexts["session"].firstMatch.exists)
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 3))
    press(app, "Close")
    XCTAssertTrue(app.tabBars.buttons["Practice"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.tabBars.buttons["Practice"].isSelected)
    XCTAssertTrue(app.buttons["practice-back"].exists)
  }
}

extension PracticeUI {
  @MainActor func testSceneWithDeepSeek() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires DeepSeek") }
    let app = freshApp()
    app.tabBars.buttons["Live Chat"].tap()
    press(app,"live-translate")
    press(app,"live-listen")
    Thread.sleep(forTimeInterval: 0.65)
    saveScreen(app,"Coffee")
    press(app,"live-type")
    let field = app.descendants(matching: .any)["live-input"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 6))
    field.tap()
    field.typeText("A latte, please.")
    press(app,"global-agent")
    XCTAssertTrue(app.buttons["agent-close"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 5))
    press(app,"agent-close")
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String,"A latte, please.")
    press(app,"live-send")
    XCTAssertTrue(app.buttons["live-transcript"].waitForExistence(timeout: 80))
    saveScreen(app,"Clarification")
    press(app,"live-hint")
    Thread.sleep(forTimeInterval: 0.5)
    saveScreen(app,"Intent")
    press(app,"live-type")
    field.tap()
    field.typeText("A small latte to take away, please. That's all, thank you.")
    press(app,"live-send")
    // A live partner can ask a follow-up. Wait for the actual response before
    // continuing, and still require a completed task, never a manual pause.
    let outcome = app.staticTexts["live-result"]
    if !outcome.waitForExistence(timeout: 18),
       app.buttons["live-type"].waitForExistence(timeout: 50), !outcome.exists {
      saveScreen(app,"Followup")
      press(app, "live-type")
      field.tap()
      field.typeText("No, thank you. Just that small takeaway latte. That’s everything.")
      press(app, "live-send")
    }
    XCTAssertTrue(outcome.waitForExistence(timeout: 80))
    Thread.sleep(forTimeInterval: 0.6)
    saveScreen(app,"Outcome")
    XCTAssertTrue(app.staticTexts["Task complete"].exists || app.staticTexts["live-result"].label == "Task complete")
    press(app,"live-keep")
    press(app,"clip-save")
    press(app,"live-again")
    XCTAssertTrue(app.buttons["live-warm"].waitForExistence(timeout: 7))
    saveScreen(app,"Bakery")
    app.tabBars.buttons["Notebook"].tap()
    XCTAssertTrue(app.buttons["clip-live"].waitForExistence(timeout: 6))
    saveScreen(app,"SavedTurn")
  }

  @MainActor func testPracticeTabsAndDrafts() {
    let app = freshApp()
    app.tabBars.buttons["Practice"].tap()
    press(app, "practice-choice")
    saveScreen(app,"Choose")
    press(app,"daily-choice-0")
    XCTAssertTrue(app.buttons["daily-rate-2"].waitForExistence(timeout: 5))
    Thread.sleep(forTimeInterval:0.4)
    saveScreen(app,"ChoiceReply")
    press(app,"daily-rate-2")
    press(app,"practice-gap")
    saveScreen(app,"Gap")
    let field = app.textFields["daily-input"]
    field.tap()
    field.typeText("draft")
    press(app,"practice-dictation")
    press(app,"daily-play")
    saveScreen(app,"Spell")
    press(app,"practice-gap")
    XCTAssertEqual(field.value as? String,"draft")
    press(app,"global-agent")
    press(app,"agent-close")
    XCTAssertEqual(field.value as? String,"draft")
    saveScreen(app,"Fill")
    press(app,"daily-check")
    Thread.sleep(forTimeInterval:0.45)
    saveScreen(app,"GapAnswer")
    press(app,"daily-rate-1")
    press(app,"practice-speak")
    press(app,"speak-hint")
    XCTAssertTrue(app.staticTexts["speak-letter"].waitForExistence(timeout:4))
    Thread.sleep(forTimeInterval:0.35)
    saveScreen(app,"Speak")
    press(app,"speak-reveal")
    press(app,"daily-rate-3")
    press(app,"speak-again")
    press(app,"speak-reveal")
    press(app,"repeat-done")
    saveScreen(app,"SpokenAgain")
    press(app,"practice-free")
    XCTAssertTrue(app.buttons["practice-shelf"].waitForExistence(timeout:4))
    Thread.sleep(forTimeInterval:0.35)
    saveScreen(app,"Free")
    press(app,"practice-shelf")
    XCTAssertTrue(app.buttons["shelf-type"].waitForExistence(timeout: 6))
    saveScreen(app,"Library")
  }
}
extension PracticeUI {
  @MainActor func testWordEvidence() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-word-study","-freshStart","YES","-language","en"]
    app.launch()
    for term in ["virus","grip","session"] {
      XCTAssertTrue(app.staticTexts[term].firstMatch.waitForExistence(timeout:10))
      Thread.sleep(forTimeInterval:0.4)
      saveScreen(app,term)
      press(app,"home-meaning")
      saveScreen(app,term+"Back")
      press(app,"home-rate-3")
    }
  }
}

extension PracticeUI {
  @MainActor func testInkExample() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires DeepSeek") }
    let app = freshApp()
    let line = app.textViews.firstMatch
    XCTAssertTrue(line.waitForExistence(timeout:6))
    let original = line.value as? String ?? line.label
    XCTAssertTrue(original.contains("fresh session"), original)
    press(app,"word-examples")
    press(app,"example-F1")
    press(app,"write-example")
    let use = app.buttons["use-example"]
    XCTAssertTrue(use.waitForExistence(timeout:55))
    press(app,"related-option")
    saveScreen(app,"GeneratedExample")
    press(app,"related-add")
    press(app,"use-example")
    XCTAssertTrue(app.buttons["word-examples"].waitForExistence(timeout:6))
    Thread.sleep(forTimeInterval:0.45)
    XCTAssertTrue(app.staticTexts["session"].firstMatch.exists)
    let changed = line.value as? String ?? line.label
    XCTAssertNotEqual(original, changed)
    XCTAssertTrue(changed.localizedCaseInsensitiveContains("session"))
    XCTAssertTrue(changed.localizedCaseInsensitiveContains("F1") || changed.localizedCaseInsensitiveContains("Grand Prix"), changed)
    saveScreen(app,"Alternative")
    press(app,"word-examples")
    press(app,"use-original")
    XCTAssertTrue(app.buttons["word-examples"].waitForExistence(timeout:6))
    Thread.sleep(forTimeInterval:0.35)
    XCTAssertEqual(original, line.value as? String ?? line.label)
    saveScreen(app,"Original")
  }
  @MainActor func testLookUpAndSave() {
    let app = freshApp()
    let ex = app.textViews.firstMatch
    XCTAssertTrue(ex.waitForExistence(timeout:6))
    // Tap inside “fresh” in “We started a fresh session”, away from the next word.
    ex.coordinate(withNormalizedOffset:CGVector(dx:0.39,dy:0.13)).tap()
    XCTAssertTrue(app.buttons["lookup-sentence"].waitForExistence(timeout:6))
    let summary = app.staticTexts["lookup-gloss"].firstMatch
    XCTAssertTrue(summary.waitForExistence(timeout:5))
    XCTAssertTrue(summary.label.contains("新鲜"))
    saveScreen(app,"Lookup")
    press(app,"lookup-sentence")
    let field = app.descendants(matching:.any)["clip-note"].firstMatch
    press(app,"clip-note")
    field.typeText("Remember this context")
    saveScreen(app,"Annotate")
    press(app,"clip-save")
    press(app,"Done")
    app.tabBars.buttons["Notebook"].tap()
    XCTAssertTrue(app.staticTexts["Remember this context"].waitForExistence(timeout:6))
    saveScreen(app,"Clip")
    press(app,"clip-practice")
    XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout:6))
    saveScreen(app,"ClipDrill")
  }
}

extension PracticeUI {
  @MainActor func testVoiceFallback() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-freshStart","YES","-language","en","-deny-course-mic"]
    app.launch()
    press(app,"word-menu")
    press(app,"listen-first")
    press(app,"listen-again")
    saveScreen(app,"ListenFirst")
    press(app,"home-meaning")
    XCTAssertTrue(app.buttons["home-rate-1"].waitForExistence(timeout:5))
    app.tabBars.buttons["Live Chat"].tap()
    press(app,"live-mic")
    XCTAssertTrue(app.descendants(matching:.any)["live-input"].firstMatch.waitForExistence(timeout:6))
    saveScreen(app,"TypingFallback")
    press(app,"live-scenes")
    press(app,"scene-grip")
    XCTAssertTrue(app.staticTexts["Team radio"].firstMatch.waitForExistence(timeout:5))
    Thread.sleep(forTimeInterval:0.35)
    saveScreen(app,"Radio")
  }
  @MainActor func testSelectInTranscript() {
    let app = freshApp(silent: false)
    app.tabBars.buttons["Notebook"].tap()
    press(app,"open-library")
    press(app,"shelf-type")
    press(app,"Listen")
    press(app,"entry-audio-last-train")
    press(app,"Next sentence")
    app.buttons["play"].tap()
    press(app,"Show transcript")
    let line = app.textViews.firstMatch
    XCTAssertTrue(line.waitForExistence(timeout:6))
    saveScreen(app,"Words")
    line.coordinate(withNormalizedOffset:CGVector(dx:0.12,dy:0.22)).tap()
    XCTAssertTrue(app.buttons["lookup-phrase"].waitForExistence(timeout:5))
    saveScreen(app,"DuringListening")
    press(app,"Done")
    XCTAssertTrue(app.staticTexts["position"].label.hasPrefix("2 /"))
    saveScreen(app,"ResumeLine")
  }
}

extension PracticeUI {
  @MainActor func testLiveStates() {
    let app = freshApp()
    app.tabBars.buttons["Live Chat"].tap()
    saveScreen(app,"Chat")
    press(app,"live-translate")
    Thread.sleep(forTimeInterval:0.4)
    saveScreen(app,"Bilingual")
    press(app, "live-warm")
    Thread.sleep(forTimeInterval:0.4)
    saveScreen(app,"Warm")
    press(app, "live-slow")
    press(app, "live-end")
    XCTAssertEqual(app.staticTexts["live-result"].label, "Conversation paused")
    saveScreen(app, "Paused")
    press(app, "live-resume")
    press(app, "live-type")
    let field = app.descendants(matching: .any)["live-input"].firstMatch
    field.tap()
    field.typeText("A small latte")
    press(app, "live-end")
    press(app, "live-resume")
    XCTAssertTrue(field.waitForExistence(timeout: 4))
    XCTAssertEqual(field.value as? String, "A small latte")
    saveScreen(app, "Resumed")
  }

  @MainActor func testLiveRevision() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires DeepSeek") }
    let app = freshApp()
    app.tabBars.buttons["Live Chat"].tap()
    press(app, "live-type")
    let field = app.descendants(matching: .any)["live-input"].firstMatch
    field.tap()
    field.typeText("I wants a small latte to go, please. That is all.")
    press(app, "live-send")
    XCTAssertTrue(app.staticTexts["live-result"].waitForExistence(timeout: 75))
    XCTAssertEqual(app.staticTexts["live-result"].label, "Task complete")
    XCTAssertTrue(app.staticTexts["live-target-feedback"].label.contains("You used"))
    Thread.sleep(forTimeInterval: 0.6)
    saveScreen(app, "Revision")
    press(app, "live-transcript")
    XCTAssertTrue(app.navigationBars["Transcript"].waitForExistence(timeout: 5))
    saveScreen(app, "Transcript")
  }

  @MainActor func testPhotoControl() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-word-study","-freshStart","YES","-language","en"]
    app.launch()
    XCTAssertTrue(app.staticTexts["virus"].firstMatch.waitForExistence(timeout:10))
    press(app, "word-options")
    XCTAssertTrue(app.buttons["word-live"].waitForExistence(timeout:4))
    XCTAssertFalse(app.buttons["word-photo-toggle"].exists)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.19)).tap()
    press(app,"home-meaning")
    press(app,"home-rate-3")
    XCTAssertTrue(app.staticTexts["grip"].firstMatch.waitForExistence(timeout:6))
    for (title, name) in [("Hide photo for this word","Hidden"), ("Show photo","Restored")] {
      press(app, "word-options")
      let control = app.buttons["word-photo-toggle"]
      XCTAssertTrue(control.waitForExistence(timeout: 4))
      XCTAssertEqual(control.label, title)
      press(app, "word-photo-toggle")
      Thread.sleep(forTimeInterval: 0.75)
      saveScreen(app, name)
    }
  }
}

extension PracticeUI {
  @MainActor func testLiveLargeText() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-language", "en", "-freshStart", "YES",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
    app.launch()
    app.tabBars.buttons["Live Chat"].tap()
    press(app, "live-translate")
    Thread.sleep(forTimeInterval: 0.5)
    let audio = app.buttons["live-listen"]
    let slow = app.buttons["live-slow"]
    XCTAssertGreaterThanOrEqual(audio.frame.height,44)
    XCTAssertLessThanOrEqual(audio.frame.maxX, slow.frame.minX)
    XCTAssertLessThanOrEqual(slow.frame.maxX, app.frame.maxX)
    saveScreen(app,"Large")
    press(app,"live-end")
    XCTAssertTrue(app.buttons["live-resume"].waitForExistence(timeout: 4))
    saveScreen(app,"LargePause")
  }
}

extension PracticeUI {
  @MainActor func testThreeDayPhotos() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires real DeepSeek") }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-photo-study","-freshStart","YES","-language","en"]
    app.launch()
    XCTAssertTrue(app.staticTexts["sketch"].waitForExistence(timeout:10))
    let image = app.descendants(matching:.any)["word-photo-visible-单词/sketch"].firstMatch
    guard image.waitForExistence(timeout:80) else {
      saveScreen(app,"MissingPhoto")
      return XCTFail("Expected a prepared sketch photo")
    }
    Thread.sleep(forTimeInterval:0.5)
    saveScreen(app,"NewWord")
    press(app,"home-meaning")
    press(app,"home-rate-3")
    XCTAssertTrue(app.staticTexts["server"].waitForExistence(timeout:5))
    // The verifier may decline an image. No placeholder or extra action
    // should prevent study of the next card in either case.
    XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout:5))
    Thread.sleep(forTimeInterval:0.7)
    saveScreen(app,"NextWord")
    press(app,"word-menu")
    press(app,"menu-due")
    let hint = app.buttons["word-photo-hint"]
    XCTAssertTrue(hint.waitForExistence(timeout:10))
    let grip = app.descendants(matching:.any)["word-photo-visible-单词/grip"].firstMatch
    XCTAssertFalse(grip.exists)
    saveScreen(app,"BeforeHint")
    hint.tap()
    XCTAssertTrue(grip.waitForExistence(timeout:6))
    Thread.sleep(forTimeInterval:0.5)
    saveScreen(app,"AfterHint")
    press(app,"reveal")
    press(app,"rate-3")
  }
}

extension PracticeUI {
  @MainActor func revealSwitch(_ element: XCUIElement, in app: XCUIApplication) {
    XCTAssertTrue(element.waitForExistence(timeout: 5))
    // A Form can report a switch as hittable even behind the navigation toolbar.
    for _ in 0..<6 {
      let y = element.frame.midY
      let bounds = app.frame
      if y > app.navigationBars.firstMatch.frame.maxY + 28 && y < bounds.maxY - 60
        && element.isHittable { return }
      let direction: CGFloat = y < bounds.midY ? 1 : -1
      let start = app.coordinate(withNormalizedOffset:CGVector(dx:0.46,dy:0.5))
      start.press(forDuration:0.12,thenDragTo:start.withOffset(CGVector(dx:0,dy:direction * 185)),
        withVelocity:.slow,thenHoldForDuration:0.2)
    }
    XCTFail("Switch covered by navigation or outside the visible form")
  }
  @MainActor func revealPhotoSettings(_ app: XCUIApplication) {
    let toggle = app.switches["auto-photos"].firstMatch
    for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
    revealSwitch(toggle,in:app)
  }
  @MainActor func testWordPhotoPermission() {
    let app = freshApp()
    press(app,"word-menu")
    press(app,"settings")
    revealPhotoSettings(app)
    let general = app.switches["auto-photos"].firstMatch
    XCTAssertTrue(general.waitForExistence(timeout:5))
    let preparation = app.switches["ink-word-photos"].firstMatch
    XCTAssertFalse(preparation.exists)
    general.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.5)).tap()
    XCTAssertTrue(preparation.waitForExistence(timeout:5))
    XCTAssertEqual(preparation.value as? String,"0")
    revealSwitch(preparation,in:app)
    preparation.coordinate(withNormalizedOffset:CGVector(dx:0.91,dy:0.5)).tap()
    XCTAssertEqual(preparation.value as? String,"1")
    revealSwitch(general,in:app)
    saveScreen(app,"Permission")
    general.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.5)).tap()
    XCTAssertTrue(preparation.waitForNonExistence(timeout:3))
    app.buttons["Save"].tap()
    XCTAssertTrue(app.buttons["word-menu"].waitForExistence(timeout:5))
  }
}

extension PracticeUI {
  @MainActor func testFavoriteScenes() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else {throw XCTSkip("Requires DeepSeek and Exa")}
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-scene-study","-freshStart","YES","-language","en"]
    app.launch()
    for (word,name) in [("dropdown","Menu"),("pivot","Friends"),("shocked","Speed"),("cookie","Cookies")] {
      XCTAssertTrue(app.staticTexts[word].firstMatch.waitForExistence(timeout:15))
      let trigger = app.buttons["open-scene"].firstMatch
      if !trigger.waitForExistence(timeout:name == "Menu" ? 85 : 12) {
        saveScreen(app,name+"Empty")
        XCTFail("No verified image for " + word)
        return
      }
      Thread.sleep(forTimeInterval:0.5)
      saveScreen(app,name)
      trigger.tap()
      XCTAssertTrue(app.staticTexts["scene-cue"].waitForExistence(timeout:5))
      Thread.sleep(forTimeInterval:0.5)
      saveScreen(app,name+"Source")
      if name=="Menu" {
        press(app,"scene-zoom")
        XCTAssertTrue(app.buttons["end-zoom"].waitForExistence(timeout:4))
        Thread.sleep(forTimeInterval:0.65)
        saveScreen(app,"FullScreen")
        press(app,"end-zoom")
      }
      press(app,"close-scene")
      press(app,"home-meaning")
      press(app,"home-rate-3")
    }
  }
}

extension PracticeUI {
  @MainActor func testPreparedWordGallery() throws {
    guard ProcessInfo.processInfo.environment["RUN_INK_WINDOW"] == "1" else {
      throw XCTSkip("Needs an exported three-day plan with verified image files")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-art-window","-freshStart","YES","-language","en"]
    app.launch()
    press(app,"word-menu")
    press(app,"word-gallery")
    for (index,word) in ["command","debugging","modal"].enumerated() {
      if index > 0 { app.segmentedControls.firstMatch.buttons.element(boundBy:index).tap() }
      Thread.sleep(forTimeInterval:1.1)
      saveScreen(app,"Day" + String(index))
      press(app,"gallery-" + word)
      XCTAssertTrue(app.staticTexts[word].firstMatch.waitForExistence(timeout:6))
      Thread.sleep(forTimeInterval:0.9)
      saveScreen(app,"Detail" + word)
      if index == 1 {
        press(app,"open-scene")
        XCTAssertTrue(app.staticTexts["scene-cue"].waitForExistence(timeout:5))
        saveScreen(app,"Source")
        press(app,"close-scene")
      }
      app.navigationBars.firstMatch.buttons.element(boundBy:0).tap()
    }
    press(app,"gallery-done")
    XCTAssertTrue(app.buttons["word-menu"].firstMatch.waitForExistence(timeout:5))
    saveScreen(app,"Back")
  }
}

extension PracticeUI {
  @MainActor func testPreparedReactions() throws {
    guard ProcessInfo.processInfo.environment["RUN_INK_CLIP_REPLAY"] == "1" else {
      throw XCTSkip("Requires real exported clip records")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-art-window","-art-clips","-freshStart","YES","-language","en"]
    app.launch()
    press(app,"word-menu")
    press(app,"word-gallery")
    for word in ["shocked","pivot"] {
      press(app,"gallery-" + word)
      XCTAssertTrue(app.buttons["open-scene"].firstMatch.waitForExistence(timeout:6))
      Thread.sleep(forTimeInterval:0.55)
      saveScreen(app,word)
      press(app,"open-scene")
      XCTAssertTrue(app.staticTexts["scene-cue"].waitForExistence(timeout:6))
      Thread.sleep(forTimeInterval:0.55)
      saveScreen(app,word+"Source")
      press(app,"close-scene")
      app.navigationBars.firstMatch.buttons.element(boundBy:0).tap()
    }
    press(app,"gallery-done")
  }
}

extension PracticeUI {
  @MainActor func testInterestWindowReactions() throws {
    guard ProcessInfo.processInfo.environment["INK_UNSEEN"] == "1" else { throw XCTSkip("Isolated opt-in gallery replay") }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-art-window","-art-channels","-freshStart","YES","-language","en"]
    app.launch()
    press(app,"word-menu")
    press(app,"word-gallery")
    app.segmentedControls.firstMatch.buttons.element(boundBy:2).tap()
    Thread.sleep(forTimeInterval:1.2)
    saveScreen(app,"InterestDay")
    for word in ["confident","satisfaction"] {
      press(app,"gallery-" + word)
      XCTAssertTrue(app.buttons["open-scene"].firstMatch.waitForExistence(timeout:6))
      Thread.sleep(forTimeInterval:0.7)
      saveScreen(app,word)
      press(app,"open-scene")
      XCTAssertTrue(app.staticTexts["scene-cue"].waitForExistence(timeout:6))
      Thread.sleep(forTimeInterval:0.6)
      saveScreen(app,word+"Source")
      press(app,"close-scene")
      app.navigationBars.firstMatch.buttons.element(boundBy:0).tap()
    }
    press(app,"gallery-done")
  }
}

extension PracticeUI {
  @MainActor func testLineReplay() throws {
    let env=ProcessInfo.processInfo.environment
    guard let names=env["INK_REPLAY"] else {throw XCTSkip("Prepared isolated replay")}
    continueAfterFailure=false
    for word in names.components(separatedBy:",") {
      let app=XCUIApplication()
      app.launchArguments=["-ui-testing","-art-window","-art-lines","-silent-gallery-test","-freshStart","YES","-language","en"]
      if word == "settings" {app.launchArguments.append("-shelf-picker")}
      else if word != "index" {app.launchArguments += ["-line-focus",word]}
      app.launch()
      if word=="settings" {
        press(app,"word-menu")
        press(app,"settings")
    revealPhotoSettings(app)
        app.swipeUp()
        let picker=app.buttons.matching(NSPredicate(format:"identifier == %@ OR label CONTAINS %@", "spoken-picker","Original lines")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout:6))
        picker.tap()
        app.swipeUp()
        let active=app.switches["ink-shelf-enabled"].firstMatch
        XCTAssertTrue(active.waitForExistence(timeout:6))
        XCTAssertEqual(active.value as? String,"1")
        XCTAssertTrue(app.switches["spoken-Friends"].exists)
        XCTAssertTrue(app.switches["spoken-Formula 1"].exists)
        saveScreen(app,"LibrarySettings")
        active.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.5)).tap()
        XCTAssertEqual(active.value as? String,"0")
        XCTAssertFalse(app.switches["spoken-Friends"].exists)
        XCTAssertFalse(app.switches["spoken-Formula 1"].exists)
      } else if word=="index" {
        press(app,"word-menu")
        press(app,"word-gallery")
        for i in 0..<3 {
          app.segmentedControls.firstMatch.buttons.element(boundBy:i).tap()
          Thread.sleep(forTimeInterval:1.2)
          saveScreen(app,"LineDay"+String(i))
        }
        press(app,"gallery-done")
      } else {
        if !app.buttons["open-scene"].firstMatch.waitForExistence(timeout:8) {
          saveScreen(app,"Failed"+word)
          XCTFail("Missing image for "+word)
          return
        }
        Thread.sleep(forTimeInterval:0.8)
        saveScreen(app,"Word"+word)
        press(app,"open-scene")
        XCTAssertTrue(app.staticTexts["scene-quote"].waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["scene-cue"].exists)
        XCTAssertTrue(app.descendants(matching:.any)["scene-original"].firstMatch.exists)
        Thread.sleep(forTimeInterval:0.6)
        if word=="explore" {
          XCTAssertTrue(app.navigationBars["iShowSpeed"].exists)
          let isFrame=app.staticTexts["scene-player-frame"].exists
          let stamp=isFrame ? "02:27" : "02:20"
          XCTAssertTrue(app.staticTexts["Play on YouTube at "+stamp].exists || app.descendants(matching:.any)["scene-original"].firstMatch.label.contains(stamp))
        }
        saveScreen(app,"Source"+word)
        if word == names.components(separatedBy:",").first {
          press(app,"scene-zoom")
          XCTAssertTrue(app.buttons["end-zoom"].firstMatch.waitForExistence(timeout:6))
          Thread.sleep(forTimeInterval:0.5)
          saveScreen(app,"Zoom"+word)
          press(app,"end-zoom")
        }
        press(app,"close-scene")
        press(app,"home-meaning")
        XCTAssertTrue(app.buttons["home-rate-2"].waitForExistence(timeout:4))
      }
      app.terminate()
    }
  }
}

extension PracticeUI {
  @MainActor func testSpokenPermission() {
    continueAfterFailure=false
    let app=freshApp()
    press(app,"word-menu")
    press(app,"settings")
    revealPhotoSettings(app)
    for name in ["auto-photos","ink-word-photos"] {
      let toggle=app.switches[name].firstMatch
      XCTAssertTrue(toggle.waitForExistence(timeout:6))
      revealSwitch(toggle,in:app)
      toggle.coordinate(withNormalizedOffset:CGVector(dx:0.91,dy:0.5)).tap()
    }
    app.swipeUp()
    let toggle = app.buttons.matching(NSPredicate(format:"identifier == %@ OR label CONTAINS %@", "spoken-picker","Original lines")).firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout:5))
    toggle.tap()
    let memes=app.switches["spoken-Memes"].firstMatch
    if !memes.exists { app.swipeUp() }
    XCTAssertTrue(memes.waitForExistence(timeout:5))
    XCTAssertEqual(memes.value as? String,"0")
    revealSwitch(memes,in:app)
    saveScreen(app,"Expanded")
    memes.coordinate(withNormalizedOffset:CGVector(dx:0.91,dy:0.5)).tap()
    XCTAssertEqual(memes.value as? String,"1")
    XCTAssertEqual(app.switches["spoken-CS50"].firstMatch.value as? String,"0")
    saveScreen(app,"MemePermission")
    app.terminate()
  }
}

extension PracticeUI {
  @MainActor func testAskAndProgressSync() {
    let app = freshApp()
    let ask = app.buttons["global-agent"].firstMatch
    XCTAssertEqual(ask.label,"Ask")
    saveScreen(app,"Today")
    ask.tap()
    XCTAssertTrue(app.buttons["agent-close"].waitForExistence(timeout:5))
    XCTAssertFalse(app.tabBars.firstMatch.exists)
    press(app,"agent-close")
    press(app,"word-menu")
    XCTAssertFalse(app.buttons["word-gallery"].exists)
    saveScreen(app,"Plan")
    press(app,"settings")
    press(app,"progress-sync")
    XCTAssertTrue(app.buttons["choose-drive"].waitForExistence(timeout:5))
    saveScreen(app,"Drive")
  }
  @MainActor func testExampleIntake() {
    let app = freshApp()
    press(app,"word-examples")
    XCTAssertTrue(app.textFields["example-topic"].waitForExistence(timeout:6))
    let ex = app.textViews.firstMatch
    XCTAssertTrue(ex.waitForExistence(timeout:6))
    saveScreen(app,"Examples")
    ex.coordinate(withNormalizedOffset:CGVector(dx:0.39,dy:0.17)).tap()
    press(app,"add-to-practice")
    XCTAssertTrue(app.buttons["undo-practice"].waitForExistence(timeout:5))
    saveScreen(app,"Added")
    press(app,"undo-practice")
    XCTAssertTrue(app.buttons["add-to-practice"].waitForExistence(timeout:5))
  }
}

extension PracticeUI {
  @MainActor func testDeferredReviews() {
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-backlog-demo", "-language", "zh", "-freshStart", "YES"]
    app.launch()
    let carry = app.buttons["backlog-plan"].firstMatch
    XCTAssertTrue(carry.waitForExistence(timeout:12))
    XCTAssertTrue(carry.label.contains("200") && carry.label.contains("30"))
    saveScreen(app,"ReviewPlan")
    press(app,"home-meaning")
    press(app,"home-rate-2")
    XCTAssertTrue(carry.label.contains("199"))
    saveScreen(app,"ReviewAfter")
  }
}

extension PracticeUI {
  @MainActor func testFocusedEntry() {
    let app = freshApp()
    let show = app.buttons["home-meaning"]
    XCTAssertTrue(show.waitForExistence(timeout: 5))
    let y = show.frame.midY
    app.swipeUp()
    XCTAssertEqual(show.frame.midY,y,accuracy:2)
    XCTAssertTrue(show.isHittable)
    XCTAssertFalse(app.descendants(matching:.any)["word-more"].exists)
    XCTAssertTrue(app.buttons["home-meaning"].isHittable)
    saveScreen(app,"Focus")
    press(app,"home-meaning")
    XCTAssertTrue(app.buttons["home-rate-2"].isHittable)
    saveScreen(app,"Meaning")
    press(app,"full-entry")
    XCTAssertTrue(app.buttons["jump-senses"].waitForExistence(timeout:6))
    XCTAssertGreaterThanOrEqual(app.textViews.count,2)
    saveScreen(app,"Entry")
    press(app,"entry-usage")
    saveScreen(app,"EntryUsage")
    press(app,"jump-senses")
    let related = app.buttons["related-academic term"].firstMatch
    XCTAssertTrue(related.waitForExistence(timeout:6))
    saveScreen(app,"Related")
    press(app,"related-academic term")
    XCTAssertTrue(app.textFields["lookup"].waitForExistence(timeout:6))
    Thread.sleep(forTimeInterval:0.65)
    saveScreen(app,"Linked")
    app.navigationBars.buttons.element(boundBy:0).tap()
    press(app,"close-entry")
    press(app,"home-rate-3")
    XCTAssertTrue(show.waitForExistence(timeout:5))
    XCTAssertFalse(app.staticTexts["session"].exists)
  }
}

extension PracticeUI {
  @MainActor func testAskForWordContrast() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires DeepSeek") }
    let app = freshApp()
    press(app,"home-meaning")
    press(app,"full-entry")
    let result = app.staticTexts["sense-result"]
    if !result.waitForExistence(timeout:2) {
      press(app,"explain-sense")
      if !result.waitForExistence(timeout:60) {
        saveScreen(app,"Unavailable")
        XCTFail("No sense-specific examples")
        return
      }
    }
    saveScreen(app,"Sense")
    XCTAssertGreaterThanOrEqual(app.textViews.count,3)
    press(app,"entry-translations")
    XCTAssertEqual(app.buttons["entry-translations"].value as? String,"Hidden")
    saveScreen(app,"EnglishOnly")
    press(app,"entry-translations")
    XCTAssertEqual(app.buttons["entry-translations"].value as? String,"Visible")
    press(app,"entry-usage")
    XCTAssertTrue(app.staticTexts["Similar words"].exists)
    saveScreen(app,"Contrast")
    press(app,"close-entry")
    XCTAssertTrue(app.buttons["home-rate-1"].waitForExistence(timeout:5))
    saveScreen(app,"AfterAsk")
    press(app,"full-entry")
    XCTAssertTrue(result.waitForExistence(timeout:4))
  }
}

extension PracticeUI {
  @MainActor func testLongWordStaysOnScreen() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-long-word-demo","-language","zh","-freshStart","YES"]
    app.launch()
    let reveal = app.buttons["home-meaning"]
    XCTAssertTrue(reveal.waitForExistence(timeout:12))
    let y = reveal.frame.midY
    app.swipeUp()
    XCTAssertEqual(reveal.frame.midY,y,accuracy:2)
    XCTAssertTrue(reveal.isHittable)
    saveScreen(app,"LongWord")
    press(app,"home-meaning")
    for i in 1...3 {
      let button = app.buttons["home-rate-\(i)"]
      XCTAssertTrue(button.isHittable)
      XCTAssertEqual(button.frame.midY,y,accuracy:3)
    }
    saveScreen(app,"LongMeaning")
    press(app,"full-entry")
    XCTAssertTrue(app.staticTexts["interoperability"].firstMatch.waitForExistence(timeout:4))
    saveScreen(app,"LongEntry")
  }
}

extension PracticeUI {
  @MainActor func testWordReadingLayout() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-language","zh","-freshStart","YES"]
    app.launch()
    XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout:12))
    press(app,"home-meaning")
    XCTAssertTrue(app.buttons["full-entry"].isHittable)
    XCTAssertTrue(app.buttons["home-rate-1"].isHittable)
    saveScreen(app,"CNAnswer")
    let translation = app.buttons["answer-translation"]
    if translation.exists {
      press(app,"answer-translation")
      XCTAssertEqual(translation.value as? String, "隐藏")
      saveScreen(app,"CNHidden")
      press(app,"answer-translation")
      XCTAssertEqual(translation.value as? String, "显示")
    }
    press(app,"full-entry")
    XCTAssertTrue(app.buttons["entry-examples"].waitForExistence(timeout:5))
    saveScreen(app,"CNExamples")
    let examples = app.buttons["entry-examples"]
    XCTAssertTrue(examples.isSelected)
    app.swipeUp()
    XCTAssertTrue(examples.isHittable)
    press(app,"other-contexts")
    app.swipeUp()
    saveScreen(app,"CNContexts")
    XCTAssertTrue(app.buttons["entry-usage"].isHittable)
    press(app,"entry-usage")
    XCTAssertTrue(app.buttons["entry-usage"].isSelected)
    saveScreen(app,"CNUse")
    app.swipeUp()
    saveScreen(app,"CNPhrases")
    XCTAssertTrue(app.buttons["jump-senses"].isHittable)
    press(app,"jump-senses")
    XCTAssertTrue(app.buttons["jump-senses"].isSelected)
    saveScreen(app,"CNDictionary")
    app.swipeUp()
    saveScreen(app,"CNSenses")
    XCTAssertTrue(examples.isHittable)
    press(app,"entry-examples")
    XCTAssertTrue(app.buttons["close-entry"].isHittable)
    press(app,"close-entry")
    press(app,"hide-meaning")
    XCTAssertTrue(app.buttons["home-meaning"].isHittable)
  }
}

extension PracticeUI {
  @MainActor func testMeaningGestures() {
    let app = freshApp()
    let reveal = app.buttons["home-meaning"]
    let options = app.buttons["word-options"].firstMatch
    XCTAssertTrue(options.waitForExistence(timeout: 5))
    let hint = app.staticTexts["meaning-swipe-hint"]
    let rate = app.buttons["home-rate-2"]
    let head = app.descendants(matching: .any)["study-headword"].firstMatch
    let y = reveal.frame.midY
    let gapY = (options.frame.maxY + reveal.frame.minY) / 2
    let blank = app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: app.frame.midX, dy: gapY))
    let side = app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: 44, dy: gapY))

    blank.press(forDuration: 0.05, thenDragTo: blank.withOffset(CGVector(dx: 10, dy: -85)))
    XCTAssertFalse(hint.exists)
    XCTAssertTrue(reveal.isHittable)
    head.swipeLeft()
    XCTAssertTrue(hint.waitForExistence(timeout: 1))
    saveScreen(app, "SwipeHint")
    XCTAssertFalse(rate.exists)
    XCTAssertEqual(reveal.frame.midY, y, accuracy: 1)
    XCTAssertTrue(hint.waitForNonExistence(timeout: 4))
    side.press(forDuration: 0.05, thenDragTo: blank)
    XCTAssertTrue(hint.waitForExistence(timeout: 1))
    XCTAssertFalse(rate.exists)
    side.tap()
    XCTAssertTrue(rate.waitForExistence(timeout: 3))
    XCTAssertFalse(hint.exists)
    for n in 1...3 { XCTAssertTrue(app.buttons["home-rate-\(n)"].isHittable) }
    saveScreen(app, "BlankTapAnswer")
    blank.tap()
    XCTAssertTrue(rate.isHittable)
    press(app, "hide-meaning")
    XCTAssertTrue(reveal.isHittable)
    XCTAssertFalse(hint.exists)
    blank.tap()
    XCTAssertTrue(rate.waitForExistence(timeout: 3))
    rate.tap()
    XCTAssertTrue(reveal.waitForExistence(timeout: 3))
    XCTAssertFalse(hint.exists)
  }

  @MainActor func testMeaningControlsStayIndependent() {
    let app = freshApp()
    let reveal = app.buttons["home-meaning"]
    press(app, "home-save")
    XCTAssertTrue(reveal.isHittable)
    press(app, "play-example")
    XCTAssertTrue(reveal.isHittable)
    reveal.doubleTap()
    XCTAssertTrue(app.buttons["home-rate-2"].waitForExistence(timeout: 3))
    press(app, "hide-meaning")
    press(app, "word-examples")
    XCTAssertTrue(app.textFields["example-topic"].waitForExistence(timeout: 5))
  }

  @MainActor func testSwipeOverMeaningButton() {
    let app = freshApp()
    let reveal = app.buttons["home-meaning"]
    let start = reveal.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
    let end = reveal.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
    start.press(forDuration: 0.05, thenDragTo: end)
    XCTAssertTrue(app.staticTexts["meaning-swipe-hint"].waitForExistence(timeout: 1))
    XCTAssertTrue(reveal.isHittable)
    reveal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
      .withOffset(CGVector(dx: 0, dy: -8)).tap()
    XCTAssertTrue(app.buttons["home-rate-2"].waitForExistence(timeout: 3))
  }

  @MainActor func testStableWordReveal() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-silent-study-test","-language","zh","-freshStart","YES"]
    app.launch()
    let reveal = app.buttons["home-meaning"]
    XCTAssertTrue(reveal.waitForExistence(timeout:12))
    let main = app.descendants(matching:.any)["study-headword"].firstMatch
    XCTAssertTrue(main.waitForExistence(timeout:5))
    let original = main.frame
    let footerY = reveal.frame.midY
    saveScreen(app,"BeforeMotion")
    Thread.sleep(forTimeInterval: 2.4)
    reveal.tap()
    XCTAssertTrue(app.buttons["full-entry"].waitForExistence(timeout:4))
    let after = main.frame
    print("Study frame before and after",original,after)
    XCTAssertEqual(after.minY, original.minY, accuracy: 1)
    XCTAssertEqual(after.height, original.height, accuracy: 1)
    XCTAssertEqual(after.width, original.width, accuracy: 1)
    saveScreen(app,"AfterMotion")
    app.swipeUp()
    let rate = app.buttons["home-rate-2"]
    XCTAssertTrue(rate.isHittable)
    XCTAssertEqual(rate.frame.midY,footerY,accuracy:2)
    saveScreen(app,"ReadBelow")
    app.swipeDown()
    press(app,"hide-meaning")
    XCTAssertTrue(reveal.isHittable)
    XCTAssertEqual(main.frame.minY, original.minY, accuracy: 1)
    saveScreen(app,"HiddenAgain")
  }

  @MainActor func testCachedEntryOffline() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires populated dictionary cache") }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-silent-study-test","-language","zh","-freshStart","YES","-entry-cache-only"]
    app.launch()
    XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout:12))
    press(app,"home-meaning")
    press(app,"full-entry")
    press(app,"jump-senses")
    XCTAssertTrue(app.staticTexts["entry-gloss-1"].firstMatch.waitForExistence(timeout:4))
    XCTAssertFalse(app.buttons["entry-translate-retry"].exists)
    saveScreen(app,"CacheGloss")
    app.swipeUp()
    XCTAssertTrue(app.staticTexts["entry-gloss-4"].firstMatch.exists)
    saveScreen(app,"CacheMore")
    press(app,"entry-examples")
    app.swipeUp()
    press(app,"other-contexts")
    app.swipeUp()
    saveScreen(app,"CacheContext")
    XCTAssertFalse(app.buttons["entry-translate-retry"].exists)
  }
}

extension PracticeUI {
  @MainActor func testThreeDaysBeforeEntry() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires locally prepared window") }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-entry-window","-entry-cache-only","-silent-study-test","-language","zh","-freshStart","YES"]
    app.launch()
    XCTAssertTrue(app.buttons["word-menu"].waitForExistence(timeout:12))
    press(app,"word-menu")
    press(app,"settings")
    XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout:5))
    let status = app.descendants(matching:.any)["translation-progress"].firstMatch
    for _ in 0..<4 where !status.isHittable { app.swipeUp(velocity: .slow) }
    XCTAssertTrue(status.waitForExistence(timeout:6))
    XCTAssertTrue(status.label.contains("300 个词的译文已备好"), status.label)
    if status.frame.midY > app.frame.height * 0.67 {
      let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.77))
      origin.press(forDuration: 0.12, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.46)), withVelocity: .slow, thenHoldForDuration: 0.25)
    }
    XCTAssertTrue(status.isHittable)
    saveScreen(app,"Ready")
    app.buttons["取消"].firstMatch.tap()
    XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout:5))
    for name in ["Discovery","Pace","Explicit","Screen"] {
      press(app,"home-meaning")
      XCTAssertTrue(app.buttons["answer-translation"].waitForExistence(timeout:6))
      saveScreen(app,name)
      if name == "Screen" { break }
      press(app,"home-rate-3")
      XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout:5))
    }
    press(app,"full-entry")
    XCTAssertTrue(app.buttons["entry-examples"].waitForExistence(timeout:6))
    XCTAssertFalse(app.buttons["entry-translate-retry"].exists)
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "换防")).firstMatch.exists)
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "筛选")).firstMatch.exists)
    saveScreen(app,"Examples")
    press(app,"other-contexts")
    app.swipeUp()
    saveScreen(app,"Contexts")
    press(app,"jump-senses")
    XCTAssertTrue(app.staticTexts["entry-gloss-1"].waitForExistence(timeout:6))
    saveScreen(app,"Dictionary")
    XCTAssertFalse(app.buttons["entry-translate-retry"].exists)
  }
}

extension PracticeUI {
  @MainActor func testDictionaryReading() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-entry-cache-only","-silent-study-test","-language","zh","-freshStart","YES"]
    app.launch()
    let notebook = app.tabBars.buttons.element(boundBy:3)
    XCTAssertTrue(notebook.waitForExistence(timeout:15))
    notebook.tap()
    press(app,"notebook-dictionary")
    let field = app.textFields["lookup"]
    XCTAssertTrue(field.waitForExistence(timeout:5))
    saveScreen(app,"Empty")
    field.tap()
    field.typeText("session")
    XCTAssertTrue(app.staticTexts["session"].firstMatch.waitForExistence(timeout:5))
    Thread.sleep(forTimeInterval:0.7)
    saveScreen(app,"Result")
    field.typeText("\n")
    Thread.sleep(forTimeInterval:0.5)
    saveScreen(app,"Reading")
    app.swipeUp()
    saveScreen(app,"More")
    app.swipeUp()
    saveScreen(app,"Further")
  }
}

extension PracticeUI {
  @MainActor func testAskHistoryLive() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires DeepSeek") }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-silent-study-test","-language","zh","-freshStart","YES"]
    app.launch()
    XCTAssertTrue(app.buttons["global-agent"].waitForExistence(timeout:15))
    press(app,"global-agent")
    let field = app.descendants(matching:.any)["message"].firstMatch
    func send(_ text: String) {
      XCTAssertTrue(field.waitForExistence(timeout:5))
      field.tap()
      field.typeText(text)
      press(app,"send")
      let done = NSPredicate(format:"enabled == false")
      let finished = XCTNSPredicateExpectation(predicate:done,object:app.buttons["send"])
      XCTAssertEqual(XCTWaiter.wait(for:[finished],timeout:80),.completed)
      XCTAssertFalse(app.buttons["重试"].exists)
      XCTAssertFalse(app.buttons["review"].exists)
    }
    send("What does undercut mean in F1? One short sentence.")
    saveScreen(app,"First")
    press(app,"agent-history")
    press(app,"history-new")
    XCTAssertFalse(app.tabBars.firstMatch.exists)
    send("How do designers use the word affordance? One short sentence.")
    press(app,"agent-history")
    XCTAssertTrue(app.buttons["history-open"].firstMatch.waitForExistence(timeout:5))
    saveScreen(app,"History")
    let search = app.searchFields.firstMatch
    search.tap()
    search.typeText("undercut")
    XCTAssertTrue(app.buttons["history-current"].waitForNonExistence(timeout:4))
    saveScreen(app,"Filter")
    press(app,"history-open")
    XCTAssertTrue(field.waitForExistence(timeout:6))
    XCTAssertFalse(app.textViews.containing(NSPredicate(format:"value CONTAINS[c] 'affordance'")).firstMatch.exists)
    send("Use that term in a short radio call.")
    saveScreen(app,"Continued")
    press(app,"agent-close")
    XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout:5))
  }
}

extension PracticeUI {
  @MainActor func testDictionaryOptions() {
    let app = freshApp()
    app.tabBars.buttons.element(boundBy:3).tap()
    press(app,"notebook-dictionary")
    let field = app.textFields["lookup"]
    XCTAssertTrue(field.waitForExistence(timeout:5))
    field.tap()
    field.typeText("running\n")
    XCTAssertTrue(app.staticTexts["run"].firstMatch.waitForExistence(timeout:6))
    press(app,"dictionary-summary")
    saveScreen(app,"Forms")
    press(app,"dictionary-summary")
    press(app,"dictionary-expand")
    press(app,"dictionary-expand")
    app.swipeDown()
    app.swipeDown()
    press(app,"lookup-clear")
    field.typeText("session\n")
    press(app,"dictionary-menu")
    XCTAssertTrue(app.buttons["Study entry"].waitForExistence(timeout:5))
    app.buttons["Study entry"].tap()
    XCTAssertTrue(app.buttons["Practise this word"].waitForExistence(timeout:5))
  }

  @MainActor func testHistoryOptions() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-silent-study-test","-language","en","-freshStart","YES","-tool-fixture"]
    app.launch()
    XCTAssertTrue(app.buttons["global-agent"].waitForExistence(timeout:12))
    press(app,"global-agent")
    let field = app.descendants(matching:.any)["message"].firstMatch
    field.tap()
    field.typeText("For two weeks, 70% F1 vocabulary and 30% IELTS, then back to IELTS.")
    press(app,"send")
    XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout:10))
    press(app,"agent-history")
    press(app,"history-options")
    press(app,"Rename")
    let title = app.alerts.textFields.firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:5))
    title.tap()
    title.typeText(" Recap")
    app.alerts.buttons["Save"].tap()
    let renamed = app.buttons["history-current"].firstMatch
    XCTAssertTrue(renamed.label.contains("Recap"))
    press(app,"history-new")
    XCTAssertTrue(app.buttons["undo"].waitForNonExistence(timeout:5))
    press(app,"agent-history")
    press(app,"history-open")
    XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout:5))
    press(app,"agent-history")
    press(app,"history-options")
    press(app,"Delete")
    app.buttons["Delete"].firstMatch.tap()
    XCTAssertTrue(renamed.waitForNonExistence(timeout:5))
  }
}

extension PracticeUI {
  @MainActor func testDictionaryTranslationCache() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires DeepSeek") }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing","-silent-study-test","-language","zh","-freshStart","YES"]
    app.launch()
    let notebook = app.tabBars.buttons.element(boundBy:3)
    XCTAssertTrue(notebook.waitForExistence(timeout:15))
    notebook.tap()
    press(app,"notebook-dictionary")
    press(app,"session")
    let translate = app.buttons["lookup-translate"]
    XCTAssertTrue(app.staticTexts["entry-gloss-1"].waitForExistence(timeout:5))
    if translate.exists {
      press(app,"lookup-translate")
      XCTAssertTrue(translate.waitForNonExistence(timeout:5))
      XCTAssertTrue(app.activityIndicators.firstMatch.waitForNonExistence(timeout:75))
      XCTAssertFalse(translate.exists)
    }
    press(app,"dictionary-translation")
    press(app,"dictionary-translation")
    saveScreen(app,"Translated")
    press(app,"完成")
    press(app,"notebook-dictionary")
    press(app,"session")
    XCTAssertTrue(app.buttons["dictionary-translation"].waitForExistence(timeout:8))
    XCTAssertFalse(translate.exists)
  }
}
