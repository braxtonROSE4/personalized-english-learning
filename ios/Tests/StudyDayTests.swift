import XCTest

@testable import EnglishPractice

final class StudyDayTests: XCTestCase {
  @MainActor private func schoolDay(due: Int = 0, target: Int = 12) throws -> Store {
    let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = folder.appendingPathComponent("practice.json")
    addTeardownBlock {
      let prefs = Preferences.current
      for key in prefs.dictionaryRepresentation().keys where key.hasPrefix("reading.\(file.path).") {
        prefs.removeObject(forKey: key)
      }
      try FileManager.default.removeItem(at: folder)
    }
    let s = Store(file: file)
    s.testingCalendar = true
    s.today = "2027-01-12"
    let words = (0..<max(40, due + target)).map {
      Material(id: "w\($0)", kind: .word, title: "Study term \($0)", body: "Definition \($0)")
    }
    let q = Quiz(question: "Where?", choices: ["Park", "Library", "Bank"], answer: 1, reason: "Books")
    let body = "I left my desk.\nI turned left.\nI went to the library."
    let articles = ["a","b","c"].map {
      Material(id: $0, kind: .reading, title: "A trip \($0)", body: body, quiz: $0 == "c" ? nil : [q,q])
    }
    let listening = Material(id: "audio", kind: .listening, title: "Turn left", body: body, quiz: [q])
    var archive = Archive(learner: LearningState(source: "list/Week"), plan: Plan(daily: target),
      materials: words + articles + [listening], lists: ["Week": words.map(\.id)])
    for m in words.prefix(due) {
      let previous = "2027-01-08"
      archive.attempts.append(Attempt(item: m.id, day: previous, mode: .meaning, rating: 2, title: m.title))
      archive.memory[Memory.key(m.id,.meaning)] = Memory.project(m.id,.meaning,previous,2,nil)
    }
    XCTAssertTrue(s.save(archive, library: true))
    return s
  }

  @MainActor private func grade(_ s: Store, _ card: TaskCard) {
    XCTAssertTrue(s.record(card, 3, question: card.item.title, response: nil, answer: card.item.body, correct: nil))
  }

  func testWordRatingAfterInterruptedReveal() {
    let start = ContinuousClock.now
    let reveal = WordReveal(cardID: "word", opened: start)
    XCTAssertFalse(reveal.accepts("word", at: start.advanced(by: .milliseconds(120))))
    XCTAssertTrue(reveal.accepts("word", at: start.advanced(by: .milliseconds(250))))
    XCTAssertTrue(reveal.accepts("word", at: start.advanced(by: .seconds(12))))
    XCTAssertFalse(reveal.accepts("other", at: start.advanced(by: .seconds(12))))
  }

  @MainActor func testWordQueueAfterRatingAndDayChange() throws {
    let s = try schoolDay(due: 150, target: 30)
    XCTAssertTrue(s.edit { $0.plan.reviewLimit = 120 })
    XCTAssertEqual(s.reviewWords.count, 120)
    XCTAssertEqual(s.deferredReviews, 30)
    let initial = s.data
    let first = try XCTUnwrap(s.todayCards.first)
    for expected in 1...6 {
      let card = try XCTUnwrap(s.todayCards.first)
      XCTAssertFalse(s.studiedIDs.contains(card.item.id))
      grade(s, card)
      XCTAssertEqual(s.wordsDone, expected)
      XCTAssertNotEqual(s.todayCards.first?.id, card.id)
      XCTAssertFalse(s.allWordReviews.contains { $0.item.id == card.item.id })
    }
    XCTAssertEqual(s.learned, 3)
    XCTAssertEqual(s.reviewWords.count, 117)
    s.today = "2027-01-13"
    XCTAssertEqual(s.wordsDone, 0)
    XCTAssertEqual(s.learned, 0)
    s.today = "2027-01-12"
    XCTAssertEqual(s.wordsDone, 6)
    XCTAssertTrue(s.save(initial, library: true))
    XCTAssertEqual(s.wordsDone, 0)
    XCTAssertEqual(s.todayCards.first?.id, first.id)
    XCTAssertEqual(s.reviewWords.count, 120)
  }

  func testDailyExampleSelection() throws {
    let word = Material(kind: .word, title: "session", body: "conversation",
      example: "We started a fresh session.\nThe session ended early.\nI closed the session.\nA session just started.")
    for (title, rows) in DailyExamples.course {
      XCTAssertGreaterThanOrEqual(Set(rows.map(DailyExamples.identity)).count, 3)
      XCTAssertTrue(rows.allSatisfy { PhotoBrief.has($0.key, title) })
    }
    let config = Material(id: "单词/config", kind: .word, title: "config", body: "Configuration")
    XCTAssertEqual(DailyExamples(config).lines(day: "2026-12-23", chosen: nil, generated: nil).count, 3)
    let local = DailyExamples(word)
    let first = local.lines(day: "2026-12-23", chosen: nil, generated: nil)
    XCTAssertEqual(first.count, 3)
    XCTAssertEqual(first.first?.text, word.firstExample)
    XCTAssertEqual(Set(first.map(\.id)).count, 3)
    XCTAssertEqual(first.map(\.id), local.lines(day: "2026-12-23", chosen: nil, generated: nil).map(\.id))
    XCTAssertNotEqual(first.map(\.id), local.lines(day: "2026-12-24", chosen: nil, generated: nil).map(\.id))
    let selected = "Please reopen this session."
    XCTAssertEqual(local.lines(day: "2026-12-24", chosen: selected, generated: nil)[1].text, selected)
  }

  func testExamplePoolReusesValidatedBatches() async throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let item = Material(kind: .word, title: "session", body: "conversation", example: "A session ended.")
    let related = RelatedExpression(term: "chat window", meaning: "聊天窗口", sentence: "I closed the chat window.")
    let batch = WordVariation(sentence: "We opened a session.", related: [related],
      additional: ["The session resumed.", "Please end this session."])
    let existing = [item.firstExample]
    let pool = ExamplePool()
    let calls = expectation(description: "Only one request")
    calls.assertForOverFulfill = true
    @Sendable func load(_ pool: ExamplePool, day: String) async throws -> WordVariation {
      try await pool.fetch(item, topic: " AI ", count: 3, excluding: existing, root: root,
        day: day, automatic: false) {
          calls.fulfill()
          try await Task.sleep(nanoseconds: 10_000_000)
          return batch
        }
    }
    async let first = load(pool, day: "2026-12-23")
    async let joined = load(pool, day: "2026-12-23")
    let (a,b) = try await (first, joined)
    XCTAssertEqual(a.sentences, b.sentences)
    let next = try await load(ExamplePool(), day: "2026-12-24")
    XCTAssertEqual(next.sentences, batch.sentences)
    await fulfillment(of: [calls], timeout: 1)
    var other = item
    other.body = "meeting of parliament"
    for (word, topic) in [(other,"AI"), (item,"Music")] {
      do {
        _ = try await pool.fetch(word, topic: topic, count: 3, excluding: existing, root: root,
          day: "2026-12-23", automatic: false) { throw Tutor.invalid }
        XCTFail("Incorrect sense or topic reused")
      } catch is Problem {}
    }
    var invalid = batch
    invalid.additional = ["We opened a session!", "A session ended."]
    XCTAssertFalse(invalid.matches(item, topic: "", count: 3, excluding: existing))
    let one = WordVariation(sentence: batch.sentence, related: [related])
    XCTAssertTrue(one.matches(item, topic: "", count: 1, excluding: existing))
    XCTAssertFalse(one.matches(item, topic: "", count: 2, excluding: existing))
  }

  @MainActor func testFullReviewDayLeavesNewWords() throws {
    let s = try schoolDay(due: 151, target: 30)
    XCTAssertTrue(s.edit { $0.plan.reviewLimit = 120 })
    XCTAssertEqual(s.dailyLimit, 150)
    XCTAssertEqual(s.todayCards.filter { s.first[$0.item.id] == nil }.count, 5)
    let original = s.data
    var next = original
    for card in s.reviewWords + s.schedule.cards.prefix(3) {
      next.attempts.append(Attempt(item: card.item.id, day: s.today, mode: .meaning,
        rating: 3, title: card.item.title))
    }
    XCTAssertTrue(s.save(next, library: true))
    XCTAssertEqual(s.wordsDone, 123)
    XCTAssertEqual(s.learned, 3)
    XCTAssertEqual(s.newSlots, 27)
    XCTAssertEqual(s.deferredReviews, 31)
    XCTAssertTrue(s.reviewWords.isEmpty)
    XCTAssertFalse(s.studyDay.wordsFinished)
    XCTAssertEqual(s.todayCards.count, 10)
    XCTAssertTrue(s.edit { $0.plan.reviewLimit = 125 })
    XCTAssertEqual(s.reviewWords.count, 5)
    XCTAssertEqual(s.newSlots, 27)
  }

  @MainActor func testIndependentDailyGoals() throws {
    let s = try schoolDay(due: 9, target: 4)
    XCTAssertTrue(s.edit { $0.plan.reviewLimit = 3 })
    XCTAssertEqual(s.reviewWords.count, 3)
    XCTAssertEqual(s.newSlots, 4)
    XCTAssertEqual(s.dailyLimit, 7)
    XCTAssertEqual(s.todayCards.count, 7)
    grade(s, try XCTUnwrap(s.todayCards.first))
    XCTAssertEqual(s.todayCards.first?.item.id, "w9")
    for card in s.reviewWords { grade(s, card) }
    XCTAssertEqual(s.reviewedToday, 3)
    XCTAssertEqual(s.deferredReviews, 6)
    XCTAssertEqual(s.newSlots, 4)
    grade(s, try XCTUnwrap(s.todayCards.first))
    XCTAssertTrue(s.edit { $0.plan.reviewLimit = 0 })
    XCTAssertTrue(s.reviewWords.isEmpty)
    XCTAssertEqual(s.newSlots, 3)
    XCTAssertTrue(s.setStudyMinutes(5, for: s.today))
    XCTAssertTrue(s.edit { $0.plan.reviewLimit = 120 })
    XCTAssertGreaterThan(s.newSlots, 0)
    XCTAssertTrue(s.setStudyMinutes(nil, for: s.today))
    XCTAssertEqual(s.newSlots, 3)
    XCTAssertEqual(s.reviewWords.count, 6)
    s.today = Day.add(s.today, 1)
    XCTAssertEqual(s.learned, 0)
    XCTAssertEqual(s.reviewedToday, 0)
    XCTAssertEqual(s.newSlots, 4)
    let legacy = Plan(daily: 50, reviewLimit: nil)
    let old = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(legacy))
    XCTAssertEqual(old.reviewCap, 50)
    XCTAssertFalse(Plan(reviewLimit: -1).valid)
  }

  @MainActor func testDictionaryTodayMacReviews() throws {
    let s = try schoolDay(target: 1)
    XCTAssertTrue(s.dictionaryWordsToday.isEmpty)
    let previous = Day.add(s.today, -1)
    let id = UUID()
    var packet = s.data
    packet.mac = MacStudy(id: id, day: s.today, article: nil, reviewOrder: [], focus: [],
      tasks: [:], positions: [:])
    packet.materials.append(Material(id: "usage/test", kind: .word, title: "Example", body: "A sentence"))
    packet.materials.append(Material(id: "repeat", kind: .word, title: "STUDY  TERM 1", body: "A variant"))
    packet.attempts = [
      Attempt(item: "w0", day: previous, mode: .meaning, rating: 3, title: "Study term 0", macCredit: .new),
      Attempt(item: "w1", day: s.today, mode: .meaning, rating: 3, title: "Study term 1", macCredit: .new),
      Attempt(item: "w0", day: s.today, mode: .meaning, rating: 3, title: "Study term 0", macCredit: .review),
      Attempt(item: "w2", day: s.today, mode: .dictation, rating: 3, title: "Study term 2", macCredit: .other),
      Attempt(item: "repeat", day: s.today, mode: .choice, rating: 3, title: "STUDY  TERM 1", macCredit: .other),
      Attempt(item: "usage/test", day: s.today, mode: .gap, rating: 3, title: "Example", macCredit: .review)
    ]
    s.ready = true
    let inbox = s.file.appendingPathExtension("inbox")
    let envelope = MacEnvelope(parent: nil, revision: s.data.revision, source: "", study: packet)
    try JSONEncoder().encode(envelope).write(to: inbox)
    s.receiveMacStudy()
    XCTAssertEqual(s.data.mac?.id, id)
    XCTAssertTrue(s.todayCards.isEmpty)
    XCTAssertEqual(s.dictionaryWordsToday.map(\.id), ["repeat", "w2", "w0"])
    XCTAssertEqual(s.learned, 1)
    XCTAssertEqual(s.wordsDone, 3)
    s.today = Day.add(s.today, 1)
    XCTAssertTrue(s.dictionaryWordsToday.isEmpty)
  }

  // A short break ends after two ratings. Opening the plan cannot consume the third word.
  @MainActor func testStudentBreak() async throws {
    let s = try schoolDay()
    XCTAssertTrue(s.setStudyMinutes(5, for: s.today))
    XCTAssertEqual(s.dailyLimit, 5)
    for _ in 0..<2 { grade(s, try XCTUnwrap(s.todayCards.first)) }
    XCTAssertEqual(s.studyDay.done, 2)
    XCTAssertEqual(s.todayCards.first?.item.id, "w2")
    let reopened = Store(file: s.file)
    reopened.today = s.today
    await reopened.start()
    XCTAssertTrue(reopened.ready)
    XCTAssertEqual(reopened.todayCards.first?.item.id, "w2")
    XCTAssertEqual(reopened.dailyLimit, 5)
    XCTAssertEqual(reopened.data.attempts.count, 2)
  }

  @MainActor func testStudentLibrary() throws {
    let s = try schoolDay()
    let article = try XCTUnwrap(s.index["b"])
    let revision = s.data.revision
    s.rememberReading(article, sentence: 2, paragraph: 2)
    s.activeTab = .notebook
    s.activeTab = .vocabulary
    XCTAssertEqual(s.studyDay.article?.id, "b")
    XCTAssertEqual(s.dayMaterial(.reading)?.id, "b")
    XCTAssertEqual(s.readingBookmark(article)?.paragraph, 2)
    XCTAssertEqual(s.data.revision, revision)
    XCTAssertTrue(s.data.answers.isEmpty)
  }

  @MainActor func testStudentEvening() throws {
    let s = try schoolDay(target: 24)
    XCTAssertTrue(s.setStudyMinutes(15, for: s.today))
    let audio = try XCTUnwrap(s.dayMaterial(.listening))
    s.rememberReading(audio, sentence: 1, paragraph: 1)
    s.activeTab = .practice
    XCTAssertEqual(s.resumeMaterial(.listening)?.id, "audio")
    XCTAssertEqual(s.readingBookmark(audio)?.sentence, 1)
    XCTAssertTrue(s.answerReading(audio, question: 0, choice: 1))
    XCTAssertNil(s.dayMaterial(.listening))
    XCTAssertEqual(s.finishedToday(.listening)?.id, "audio")
    XCTAssertEqual(s.wordsDone, 0)
    XCTAssertEqual(s.dailyLimit, 15)
  }

  @MainActor func testStudentCommute() throws {
    let s = try schoolDay(due: 13, target: 8)
    XCTAssertTrue(s.edit { $0.plan.total = 13 })
    XCTAssertTrue(s.setStudyMinutes(5, for: s.today))
    XCTAssertEqual(s.studyDay.due, 10)
    XCTAssertEqual(s.deferredReviews, 3)
    let card = try XCTUnwrap(s.todayCards.first)
    grade(s, card)
    XCTAssertEqual(s.studyDay.due, 9)
    s.today = "2027-01-13"
    XCTAssertTrue(s.edit { $0.plan.total = 3000 })
    XCTAssertNil(s.availableMinutes)
    XCTAssertEqual(s.wordsDone, 0)
    XCTAssertEqual(s.reviewWords.count, 12)
    XCTAssertFalse(s.reviewWords.contains { $0.id == card.id })
    XCTAssertEqual(s.newSlots, 8)
  }

  @MainActor func testStudentQuiz() throws {
    let s = try schoolDay(target: 1)
    grade(s, try XCTUnwrap(s.todayCards.first))
    let article = try XCTUnwrap(s.studyDay.article)
    XCTAssertTrue(s.markReading(article))
    XCTAssertFalse(s.studyDay.finished)
    XCTAssertTrue(s.answerReading(article, question: 0, choice: 1))
    XCTAssertEqual(s.studyDay.article?.id, "a")
    XCTAssertFalse(s.answerReading(article, question: 0, choice: 2))
    XCTAssertTrue(s.answerReading(article, question: 1, choice: 0))
    XCTAssertFalse(s.answerReading(article, question: 1, choice: 1))
    XCTAssertEqual(s.data.exerciseDays?[s.today], 2)
    XCTAssertEqual(s.data.answers[article.id], [1,0])
    XCTAssertTrue(s.studyDay.finished)
    XCTAssertEqual(s.dayMaterial(.reading)?.id, "b")
    let next = try XCTUnwrap(s.index["b"])
    s.rememberReading(next, sentence: 1, paragraph: 1)
    XCTAssertEqual(s.studyDay.article?.id, "b")
    XCTAssertTrue(s.studyDay.finished)
    XCTAssertEqual(s.wordsDone, 1)
  }

  @MainActor func testStudentExam() throws {
    let s = try schoolDay(due: 2)
    let started = try XCTUnwrap(s.index["a"])
    s.rememberReading(started, sentence: 2, paragraph: 2)
    XCTAssertTrue(s.edit {
      $0.mac = MacStudy(id: UUID(), day: s.today, article: "b", reviewOrder: [], focus: [], tasks: [:], positions: [:])
    })
    XCTAssertTrue(s.setStudyMinutes(30, for: s.today))
    XCTAssertEqual(s.studyDay.due, 2)
    XCTAssertEqual(s.studyDay.article?.id, "b")
    XCTAssertEqual(s.dayMaterial(.reading)?.id, "b")
    XCTAssertTrue(s.studyDay.readDue)
    let assigned = try XCTUnwrap(s.index["b"])
    for i in 0...1 { XCTAssertTrue(s.answerReading(assigned, question: i, choice: 1)) }
    XCTAssertNil(s.pendingMacReading)
    XCTAssertFalse(s.studyDay.readDue)
    XCTAssertEqual(s.dayMaterial(.reading)?.id, "a")
    XCTAssertEqual(s.wordsDone, 0)
  }

  @MainActor func testWorkerLunch() throws {
    let s = try schoolDay(due: 24, target: 1)
    XCTAssertTrue(s.edit { $0.plan.total = 24 })
    XCTAssertTrue(s.setStudyMinutes(10, for: s.today))
    XCTAssertEqual(s.reviewWords.count, 20)
    XCTAssertTrue(s.schedule.cards.isEmpty)
    for _ in 0..<20 { grade(s, try XCTUnwrap(s.todayCards.first)) }
    XCTAssertEqual(s.wordsDone, 20)
    XCTAssertEqual(s.learned, 0)
    XCTAssertEqual(s.deferredReviews, 4)
    XCTAssertTrue(s.studyDay.finished)
    XCTAssertTrue(s.setStudyMinutes(nil, for: s.today))
    XCTAssertTrue(s.edit { $0.plan.total = 3000 })
    XCTAssertEqual(s.reviewWords.count, 4)
    XCTAssertEqual(s.newSlots, 1)
    XCTAssertFalse(s.studyDay.finished)
  }

  @MainActor func testWorkerMeeting() throws {
    let s = try schoolDay(due: 2)
    let outline = Outline(goal: "Pitch", audience: "Team", success: "Speak", interest: "Business",
      minutes: 25, weekdays: [3], units: ["Pitch"])
    var course = Course(plan: outline, sessions: outline.calendar(from: s.today))
    course.specialDay = s.today
    course.topic = "Pricing"
    course.sessions[0].step = 2
    course.auto = false
    XCTAssertTrue(s.recordCourse(course))
    XCTAssertTrue(s.setStudyMinutes(5, for: s.today))
    XCTAssertTrue(s.studyDay.courseDue)
    XCTAssertEqual(s.dailyLimit, 1)
    XCTAssertEqual(s.newSlots, 1)
    XCTAssertEqual(s.course?.budget(s.today, 2).minutes, 5)
    XCTAssertTrue(s.setStudyMinutes(nil, for: s.today))
    XCTAssertEqual(s.course?.budget(s.today, 2).minutes, 25)
    XCTAssertEqual(s.course?.topic, "Pricing")
    XCTAssertEqual(s.course?.sessions, course.sessions)
    XCTAssertEqual(s.data.plan.daily, 12)
    XCTAssertTrue(s.data.exerciseDays?.isEmpty ?? true)
  }

  @MainActor func testWorkerNotebook() throws {
    let s = try schoolDay(due: 1, target: 1)
    let pending = try XCTUnwrap(s.todayCards.first)
    s.markWord(DictionaryEntry(word: "backlog", zh: "待办工作"), sentence: "A backlog.", known: false)
    XCTAssertEqual(s.todayCards.first?.id, pending.id)
    XCTAssertEqual(s.wordsDone, 0)
    grade(s, pending)
    let saved = try XCTUnwrap(s.todayCards.first)
    XCTAssertEqual(saved.item.title, "backlog")
    grade(s, saved)
    XCTAssertEqual(s.wordsDone, 2)
    XCTAssertTrue(s.encountered.isEmpty)
    XCTAssertTrue(s.studyDay.wordsFinished)
  }

  @MainActor func testWorkerCall() async throws {
    let s = try schoolDay()
    let audio = try XCTUnwrap(s.index["audio"])
    s.rememberReading(audio, sentence: 2, paragraph: 2)
    let reopened = Store(file: s.file)
    reopened.today = s.today
    await reopened.start()
    XCTAssertEqual(reopened.dayMaterial(.listening)?.id, "audio")
    XCTAssertEqual(reopened.readingBookmark(audio)?.sentence, 2)
    XCTAssertFalse(reopened.finishedReading(audio))
    XCTAssertTrue(reopened.data.answers.isEmpty)
    XCTAssertEqual(reopened.data.revision, 0)
  }

  @MainActor func testWorkerOvertime() throws {
    let s = try schoolDay()
    let article = try XCTUnwrap(s.index["b"])
    XCTAssertTrue(s.markReading(article))
    XCTAssertFalse(s.markReading(article))
    XCTAssertNil(s.finishedToday(.reading))
    s.today = "2027-01-13"
    XCTAssertEqual(s.studyDay.article?.id, "b")
    for i in 0...1 { XCTAssertTrue(s.answerReading(article, question: i, choice: 1)) }
    XCTAssertEqual(s.finishedToday(.reading)?.id, "b")
    XCTAssertNil(s.data.exerciseDays?["2027-01-12"])
    XCTAssertEqual(s.data.exerciseDays?[s.today], 2)
    s.today = "2027-01-14"
    XCTAssertNil(s.finishedToday(.reading))
    XCTAssertEqual(s.dayMaterial(.reading)?.id, "a")
    let plain = try XCTUnwrap(s.index["c"])
    XCTAssertTrue(s.markReading(plain))
    XCTAssertTrue(s.studyDay.readToday)
    XCTAssertNil(s.data.exerciseDays?[s.today])
  }

  @MainActor func testWorkerTravel() throws {
    let s = try schoolDay()
    let original = s.data.plan
    XCTAssertFalse(s.setStudyMinutes(3, for: s.today))
    XCTAssertFalse(s.setStudyMinutes(61, for: s.today))
    XCTAssertEqual(s.data.revision, 0)
    XCTAssertTrue(s.setStudyMinutes(5, for: s.today))
    for _ in 0..<5 { grade(s, try XCTUnwrap(s.todayCards.first)) }
    XCTAssertTrue(s.studyDay.finished)
    let revision = s.data.revision
    XCTAssertTrue(s.setStudyMinutes(5, for: s.today))
    XCTAssertEqual(s.data.revision, revision)
    XCTAssertTrue(s.setStudyMinutes(10, for: s.today))
    XCTAssertEqual(s.newSlots, 5)
    XCTAssertEqual(s.data.attempts.count, 5)
    let oldDay = s.today
    s.today = "2027-01-13"
    XCTAssertFalse(s.setStudyMinutes(30, for: oldDay))
    XCTAssertNil(s.availableMinutes)
    XCTAssertEqual(s.dailyLimit, 12)
    XCTAssertEqual(s.data.plan, original)
  }
}
