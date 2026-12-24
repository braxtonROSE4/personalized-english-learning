import XCTest

extension PracticeUI {
  @MainActor func testRateAfterScrollAndAsk() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-silent-study-test", "-language", "en",
      "-freshStart", "YES", "-backlog-demo"]
    app.launch()
    let remaining = app.buttons["backlog-plan"]
    XCTAssertTrue(remaining.waitForExistence(timeout: 12))
    for (i, grade) in [3, 2, 1].enumerated() {
      XCTAssertTrue(remaining.label.contains("\(200 - i) reviews left"))
      press(app, "home-meaning")
      let rating = app.buttons["home-rate-\(grade)"]
      XCTAssertTrue(rating.waitForExistence(timeout: 4))
      if i == 0 {
        app.swipeUp()
        press(app, "backlog-plan")
        press(app, "agent-close")
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        saveScreen(app, "BeforeRating")
      }
      rating.tap()
      XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout: 3))
      XCTAssertTrue(remaining.label.contains("\(199 - i) reviews left"), remaining.label)
      XCTAssertFalse(rating.exists)
    }
    saveScreen(app, "AfterRatings")
  }

  @MainActor func testVocabularyHeaderLayout() {
    let app = freshApp()
    checkWordHome(app)
    saveScreen(app, "VocabularyHeader")
    let progress = app.buttons["open-progress"]
    let menu = app.buttons["word-menu"]
    let ask = app.buttons["global-agent"]
    for control in [progress, menu, ask] {
      XCTAssertTrue(control.isHittable)
      XCTAssertGreaterThanOrEqual(control.frame.height, 44)
      XCTAssertEqual(control.frame.midY, menu.frame.midY, accuracy: 1)
    }
    let left = menu.frame.minX - progress.frame.maxX
    let right = ask.frame.minX - menu.frame.maxX
    XCTAssertEqual(left, right, accuracy: 1)
    XCTAssertEqual(left, 12, accuracy: 1)
    XCTAssertEqual(menu.frame.midX, app.frame.midX, accuracy: 1)
    XCTAssertEqual(progress.frame.width, ask.frame.width, accuracy: 1)
    XCTAssertEqual(menu.frame.width, ask.frame.width, accuracy: 1)
    XCTAssertEqual(progress.frame.minX, 20, accuracy: 1)
    XCTAssertEqual(app.frame.maxX - ask.frame.maxX, 20, accuracy: 1)
    for id in ["word-examples", "word-options"] {
      let button = app.buttons[id]
      XCTAssertTrue(button.isHittable)
      XCTAssertGreaterThanOrEqual(button.frame.width + 0.001, 44)
      XCTAssertGreaterThanOrEqual(button.frame.height + 0.001, 44)
    }
    progress.tap()
    XCTAssertTrue(app.buttons["profile"].waitForExistence(timeout: 5))
    saveScreen(app, "ProgressHeader")
    press(app, "subpage-back")
    checkWordHome(app)
  }

  @MainActor func testNotebookHeaderActions() {
    let app = freshApp()
    app.tabBars.buttons["Notebook"].tap()
    for (page, actions) in [
      ("Notebook", ["open-library", "notebook-add", "global-agent"]),
      ("Library", ["subpage-back", "shelf-search", "add", "global-agent"])
    ] {
      if page == "Library" { press(app, "open-library") }
      XCTAssertTrue(app.buttons[actions[0]].waitForExistence(timeout: 5))
      saveScreen(app, page + "Header")
      var previous: CGRect?
      for id in actions {
        let button = app.buttons[id]
        XCTAssertTrue(button.isHittable, id)
        let frame = button.frame
        // XCTest can return 43.99999999999997 for a 44-point frame.
        XCTAssertGreaterThanOrEqual(frame.width + 0.001, 44, id)
        XCTAssertGreaterThanOrEqual(frame.height + 0.001, 44, id)
        if let previous {
          XCTAssertGreaterThanOrEqual(frame.minX - previous.maxX, 7, id)
          XCTAssertEqual(frame.midY, previous.midY, accuracy: 1, id)
        }
        previous = frame
      }
    }
    press(app, "shelf-search")
    XCTAssertTrue(app.buttons["dictionary"].waitForExistence(timeout: 5))
    saveScreen(app, "LibrarySearch")
    press(app, "shelf-search")
    press(app, "subpage-back")
    XCTAssertTrue(app.buttons["notebook-add"].waitForExistence(timeout: 5))
  }

  @MainActor private func checkWordHome(_ app: XCUIApplication) {
    XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout: 12))
    XCTAssertTrue(app.buttons["home-meaning"].isHittable)
    XCTAssertFalse(app.buttons["study-day"].exists)
    XCTAssertFalse(app.buttons["day-read"].exists)
  }

  @MainActor func testDailyExamplesOffline() {
    let app = freshApp()
    press(app, "word-examples")
    let heading = app.staticTexts["daily-examples"]
    XCTAssertTrue(heading.waitForExistence(timeout: 5))
    XCTAssertTrue(heading.label.contains("3/3"))
    XCTAssertGreaterThanOrEqual(app.textViews.count, 3)
    saveScreen(app, "DailyExamples")
    press(app, "use-original")
    press(app, "word-examples")
    XCTAssertTrue(heading.waitForExistence(timeout: 5))
    XCTAssertTrue(heading.label.contains("3/3"))
  }

  @MainActor func testDictionaryTodayList() {
    let app = freshApp()
    for _ in 0..<6 {
      press(app, "home-meaning")
      press(app, "home-rate-3")
    }
    app.tabBars.buttons["Notebook"].tap()
    press(app, "notebook-dictionary")
    let all = app.buttons["dictionary-today-all"]
    XCTAssertTrue(all.waitForExistence(timeout: 6))
    XCTAssertTrue(all.label.contains("6"))
    XCTAssertEqual(app.staticTexts["dictionary-words-heading"].label, "Today’s words")
    saveScreen(app, "TodayDictionary")
    all.tap()
    XCTAssertTrue(app.buttons["session"].firstMatch.waitForExistence(timeout: 5))
    saveScreen(app, "AllDictionaryWords")
    press(app, "session")
    XCTAssertTrue(app.staticTexts["session"].firstMatch.waitForExistence(timeout: 6))
    press(app, "lookup-clear")
    XCTAssertTrue(all.waitForExistence(timeout: 5))
    XCTAssertTrue(all.label.contains("6"))
  }

  @MainActor func testPracticeChoiceLayout() {
    let app = freshApp()
    app.tabBars.buttons["Practice"].tap()
    let first = app.buttons["practice-choice"]
    let reading = app.buttons["practice-reading"]
    XCTAssertTrue(app.buttons["daily-choice-3"].waitForExistence(timeout: 6))
    saveScreen(app, "PracticeLayout")
    XCTAssertEqual(first.frame.midY, reading.frame.midY, accuracy: 2)
    let bottom = app.tabBars.firstMatch.frame.minY
    for n in 0..<4 {
      let choice = app.buttons["daily-choice-\(n)"]
      XCTAssertTrue(choice.isHittable)
      XCTAssertGreaterThanOrEqual(choice.frame.height, 44)
      XCTAssertLessThanOrEqual(choice.frame.maxY, bottom)
    }
  }

  @MainActor func testPracticeReadingEntry() {
    let app = freshApp()
    app.tabBars.buttons["Practice"].tap()
    let reading = app.buttons["practice-reading"]
    XCTAssertTrue(reading.waitForExistence(timeout: 6))
    for key in ["choice", "gap", "dictation", "speak", "reading"] {
      XCTAssertTrue(app.buttons["practice-" + key].isHittable, key)
    }
    XCTAssertTrue(reading.label.contains("0/1"))
    saveScreen(app, "PracticeFive")
    press(app, "practice-gap")
    let input = app.textFields["daily-input"]
    input.tap()
    input.typeText("draft")
    saveScreen(app, "PracticeKeyboard")
    press(app, "practice-reading")
    XCTAssertTrue(app.staticTexts["One lap too late"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(input.waitForExistence(timeout: 5))
    XCTAssertEqual(input.value as? String, "draft")
    XCTAssertTrue(reading.label.contains("0/1"))
    press(app, "practice-reading")
    XCTAssertTrue(app.staticTexts["One lap too late"].waitForExistence(timeout: 5))
    press(app, "reader-quiz")
    press(app, "quiz-0-0")
    XCTAssertEqual(app.buttons["reader-quiz"].label, "Results")
    press(app, "reader-quiz")
    press(app, "reader-exit")
    XCTAssertTrue(reading.waitForExistence(timeout: 5))
    XCTAssertTrue(reading.label.contains("1/1"))
    XCTAssertEqual(input.value as? String, "draft")
    saveScreen(app, "PracticeReadDone")
    press(app, "practice-reading")
    XCTAssertTrue(app.staticTexts["The pause before hello"].waitForExistence(timeout: 5))
  }

  @MainActor func testStudyDayJourney() {
    let app = freshApp()
    XCTAssertEqual(app.tabBars.buttons.count, 4)
    checkWordHome(app)
    saveScreen(app, "DayHome")
    press(app, "word-menu")
    press(app, "study-day")
    press(app, "day-article")
    XCTAssertTrue(app.staticTexts["One lap too late"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["reader-quiz"].isHittable)
    saveScreen(app, "DayReading")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    let article = app.buttons["day-article"]
    XCTAssertTrue(article.waitForExistence(timeout: 5))
    XCTAssertTrue(article.label.contains("Paragraph 1"))
    XCTAssertTrue(article.label.contains("One lap too late"))
    XCTAssertTrue(app.buttons["day-listen"].exists)
    saveScreen(app, "DayPlan")
    press(app, "day-minutes-5")
    XCTAssertTrue(app.buttons["day-restore"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["day-words"].label.contains("0 of 5"))
    saveScreen(app, "DayFiveMinutes")
    press(app, "day-restore")
    XCTAssertTrue(app.buttons["day-restore"].waitForNonExistence(timeout: 4))
    XCTAssertTrue(app.buttons["day-words"].label.contains("0 of 10"))
    press(app, "day-words")
    press(app, "home-meaning")
    press(app, "home-rate-3")
    checkWordHome(app)
    press(app, "word-menu")
    press(app, "study-day")
    XCTAssertTrue(app.buttons["day-words"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["day-words"].label.contains("1 of 10"))
    press(app, "day-article")
    XCTAssertTrue(app.staticTexts["One lap too late"].waitForExistence(timeout: 5))
    press(app, "reader-quiz")
    press(app, "quiz-0-0")
    press(app, "reader-exit")
    XCTAssertTrue(article.waitForExistence(timeout: 5))
    XCTAssertTrue(article.label.contains("Quiz 1/1"))
    XCTAssertTrue(app.buttons["day-words"].label.contains("1 of 10"))
    press(app, "day-words")
    checkWordHome(app)
    saveScreen(app, "DayAfterQuiz")
    app.tabBars.buttons["Practice"].tap()
    press(app, "practice-free")
    press(app, "skill-reading")
    XCTAssertTrue(app.staticTexts["The pause before hello"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.tabBars.buttons["Vocabulary"].tap()
    checkWordHome(app)
    press(app, "word-menu")
    press(app, "study-day")
    XCTAssertTrue(article.waitForExistence(timeout: 5))
    XCTAssertTrue(article.label.contains("The pause before hello"))
    XCTAssertTrue(article.label.contains("Paragraph 1"))
  }

  @MainActor func testStudyDayBacklog() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-ui-testing", "-silent-study-test", "-language", "zh",
      "-freshStart", "YES", "-backlog-demo"]
    app.launch()
    checkWordHome(app)
    press(app, "word-menu")
    press(app, "study-day")
    XCTAssertTrue(app.buttons["day-review"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["day-review"].label.contains("还剩 200 个"))
    press(app, "day-minutes-5")
    XCTAssertTrue(app.buttons["day-review"].label.contains("还剩 10 个"))
    XCTAssertTrue(app.staticTexts["day-deferred"].label.contains("220"))
    XCTAssertFalse(app.buttons["day-words"].exists)
    saveScreen(app, "DayBacklog")
    press(app, "day-review")
    XCTAssertTrue(app.buttons["home-meaning"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["backlog-plan"].label.contains("220"))
    press(app, "home-meaning")
    for i in 1...3 { XCTAssertTrue(app.buttons["home-rate-\(i)"].isHittable) }
    press(app, "home-rate-2")
    checkWordHome(app)
    press(app, "word-menu")
    press(app, "study-day")
    XCTAssertTrue(app.buttons["day-review"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["day-review"].label.contains("还剩 9 个"))
    press(app, "day-restore")
    XCTAssertTrue(app.buttons["day-review"].label.contains("还剩 199 个"))
    XCTAssertTrue(app.staticTexts["day-deferred"].label.contains("30"))
    saveScreen(app, "DayRestored")
  }
}
