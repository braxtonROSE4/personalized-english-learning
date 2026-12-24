import XCTest

@testable import EnglishPractice

final class ReadingProgressTests: XCTestCase {
  private let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)

  override func tearDownWithError() throws {
    let prefs = Preferences.current
    for key in prefs.dictionaryRepresentation().keys where key.hasPrefix("reading.\(file.path).") {
      prefs.removeObject(forKey: key)
    }
    if FileManager.default.fileExists(atPath: file.path) {
      try FileManager.default.removeItem(at: file)
    }
  }

  @MainActor func testReadingResumeAndIsolation() async throws {
    let s = Store(file: file)
    let first = Material(kind: .reading, title: "Start", body: "One.\n\nTwo. Three.")
    var revised = Material(kind: .reading, title: "Second", body: "Red.\nGreen.")
    let story = Material(kind: .listening, title: "Story", body: "A. B. C.")
    var archive = Archive()
    archive.materials = [first, revised, story]
    XCTAssertTrue(s.save(archive, library: true))
    let before = try Data(contentsOf: file)
    XCTAssertNil(s.resumeMaterial(.reading))
    s.rememberReading(first, sentence: 2, paragraph: 1)
    s.rememberReading(story, sentence: 1, paragraph: 0)
    s.rememberReading(revised, sentence: 1, paragraph: 1)
    XCTAssertEqual(try Data(contentsOf: file), before)

    let resumed = Store(file: file)
    await resumed.start()
    XCTAssertEqual(resumed.resumeMaterial(.reading), revised)
    XCTAssertEqual(resumed.resumeMaterial(.listening), story)
    XCTAssertEqual(resumed.readingBookmark(first)?.sentence, 2)
    XCTAssertEqual(resumed.readingBookmark(first)?.paragraph, 1)
    XCTAssertNil(
      Store(file: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)).readingBookmark(
        first))
    resumed.rememberReading(first, sentence: -1, paragraph: 0)
    XCTAssertEqual(resumed.readingBookmark(first)?.sentence, 2)
    revised.body = "Edited text."
    archive.materials = [first, revised]
    XCTAssertTrue(resumed.save(archive, library: true))
    XCTAssertNil(resumed.readingBookmark(revised))
    XCTAssertNil(resumed.resumeMaterial(.listening))
    XCTAssertEqual(resumed.resumeMaterial(.reading), first)
    XCTAssertTrue(resumed.markReading(first))
    XCTAssertTrue(resumed.readingFinishedToday(first))
    XCTAssertNil(resumed.resumeMaterial(.reading))
    resumed.today = Day.add(resumed.today, 1)
    XCTAssertFalse(resumed.readingFinishedToday(first))
    XCTAssertTrue(resumed.finishedReading(first))
    XCTAssertFalse(resumed.markReading(first))
    XCTAssertFalse(resumed.readingFinishedToday(first))
  }

  @MainActor func testReadingCompletionRules() async throws {
    let s = Store(file: file)
    let question = Quiz(question: "Which?", choices: ["A", "B", "C"], answer: 1, reason: "B.")
    let article = Material(
      kind: .reading, title: "First", body: "One.", quiz: [question, question])
    let listening = Material(kind: .listening, title: "Next", body: "Two.", quiz: [question])
    var archive = Archive()
    archive.materials = [article, listening]
    XCTAssertTrue(s.save(archive, library: true))
    XCTAssertTrue(s.markReading(article))
    XCTAssertNil(s.data.answers[article.id])
    XCTAssertFalse(s.finishedReading(article))
    XCTAssertEqual(s.resumeMaterial(.reading), article)
    XCTAssertTrue(s.readingStatus(article).contains("0/2"))
    var stale = article
    stale.body = "Previous version."
    XCTAssertFalse(s.answerReading(stale, question: 0, choice: 1))
    XCTAssertFalse(s.answerReading(article, question: 1, choice: 0))
    XCTAssertFalse(s.answerReading(article, question: 0, choice: 3))
    XCTAssertTrue(s.answerReading(article, question: 0, choice: 0))
    XCTAssertFalse(s.answerReading(article, question: 0, choice: 1))
    XCTAssertFalse(s.finishedReading(article))
    XCTAssertTrue(s.readingStatus(article).contains("1/2"))
    let firstDay = s.today
    s.today = Day.add(firstDay, 1)
    XCTAssertTrue(s.answerReading(article, question: 1, choice: 2))
    XCTAssertEqual(s.data.answers[article.id], [0, 2])
    XCTAssertEqual(s.data.answerDates?[article.id], [firstDay, s.today])
    XCTAssertEqual(s.data.exerciseDays, [firstDay: 1, s.today: 1])
    XCTAssertTrue(s.readingFinishedToday(article))
    XCTAssertNil(s.resumeMaterial(.reading))
    XCTAssertTrue(s.answerReading(listening, question: 0, choice: 0))
    XCTAssertTrue(s.finishedReading(listening))
    XCTAssertFalse(s.data.completed.contains(listening.id))
    let reloaded = Store(file: file)
    await reloaded.start()
    XCTAssertTrue(reloaded.finishedReading(article))
    XCTAssertEqual(reloaded.data.answers[article.id], [0, 2])
    XCTAssertFalse(reloaded.readingFinishedToday(article))
  }
}
