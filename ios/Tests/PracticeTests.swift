import CryptoKit
import AVFoundation
import XCTest

@testable import EnglishPractice

final class PracticeTests: XCTestCase {
  @MainActor func makeStore() async -> Store {
    let store = Store(file: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    await store.start()
    XCTAssertTrue(store.ready)
    return store
  }
  func testSchedulerMatchesDesktop() {
    var old: Memory?
    for (date, rating, s, due) in [
      (1, 3, 2.3065, 3), (3, 2, 7.513320366762569, 11), (6, 3, 16.30850096558965, 22),
      (12, 1, 1.624369539091052, 14), (13, 3, 3.16054332180584, 16),
    ] {
      old = Memory.project("A", .meaning, String(format: "2026-12-%02d", date), rating, old)
      XCTAssertEqual(old!.state.s, s, accuracy: 0.0000001)
      XCTAssertEqual(old!.due, String(format: "2026-12-%02d", due))
    }
    let a = Memory.project("a", .meaning, "2026-12-01", 3, nil)
    let b = Memory.project("a", .meaning, "2026-12-01", 1, a)
    XCTAssertEqual(b, Memory.project("a", .meaning, "2026-12-01", 1, nil))
    XCTAssertEqual(b, Memory.project("a", .meaning, "2026-12-01", 3, b))
    XCTAssertEqual(Plan(total: 100, end: "2026-12-03").quota(0, day: "2026-12-01"), 34)
  }
  @MainActor func testCourseAndProgress() async throws {
    let s = await makeStore()
    XCTAssertGreaterThan(s.catalog.count, 20000)
    XCTAssertEqual(s.catalog.count, s.index.count)
    let c = try XCTUnwrap(s.newCards.first)
    XCTAssertTrue(s.record(c, 3, question: "a", response: nil, answer: "b", correct: nil))
    XCTAssertTrue(s.record(c, 1, question: "a", response: nil, answer: "b", correct: false))
    XCTAssertEqual(s.learned, 1)
    XCTAssertTrue(s.weakIDs.contains(c.item.id))
    s.today = Day.add(s.today, 1)
    XCTAssertEqual(s.due.first?.item.id, c.item.id)
    XCTAssertEqual(s.learned, 0)
    XCTAssertEqual(s.data.attempts.count, 2)
    let entry = try XCTUnwrap(DictionaryEntry.find("running"))
    XCTAssertEqual(entry.word, "run")
    XCTAssertFalse(entry.examples.isEmpty)
    XCTAssertFalse(entry.zh.isEmpty)
    XCTAssertNil(DictionaryEntry.find("missingwordzzz"))
  }
  @MainActor func testBatchUndoAndInvalidation() async throws {
    let s = await makeStore()
    let item = Material(kind: .word, title: "agent sample phrase", body: "测试短语")
    let batch = Batch(revision: 0, items: [item], plan: Plan(daily: 24))
    var draft = s.data
    draft.pending = batch
    XCTAssertTrue(s.save(draft))
    let reopened = Store(file: s.file)
    await reopened.start()
    XCTAssertEqual(reopened.data.pending?.id, batch.id)
    XCTAssertTrue(reopened.apply(batch, fromAgent: true))
    XCTAssertFalse(reopened.apply(batch, fromAgent: true))
    let saved = Store(file: s.file)
    await saved.start()
    XCTAssertEqual(saved.data.plan.daily, 24)
    saved.undo()
    XCTAssertNil(saved.index[item.id])
    XCTAssertEqual(saved.data.plan.daily, 10)
    XCTAssertFalse(saved.apply(batch, fromAgent: false))
    XCTAssertTrue(s.apply(batch, fromAgent: true))
    s.bookmark(item)
    s.undo()
    XCTAssertNotNil(s.index[item.id])
    XCTAssertTrue(s.data.saved.contains(item.id))
    let invalid = Material(
      kind: .reading, title: "x", body: "text",
      quiz: [Quiz(question: "?", choices: ["one", "two", "three"], answer: 3, reason: "test")])
    XCTAssertThrowsError(
      try s.validate(Batch(revision: s.data.revision, items: [invalid]), generated: true))
    let bad = Store(file: URL(fileURLWithPath: "/dev/null/not-available"))
    XCTAssertFalse(bad.edit { $0.plan.daily = 21 })
    XCTAssertEqual(bad.data.plan.daily, 10)
  }
  func testForbiddenToolAndInvalidSearch() async {
    let harness = Harness(
      items: [], plan: Plan(), revision: 0,
      client: Client(call: { _, _ in
        [
          "choices": [
            [
              "message": [
                "tool_calls": [["id": "1", "function": ["name": "remove_all", "arguments": "{}"]]]
              ]
            ]
          ]
        ]
      }))
    for search in ["", "missing"] {
      do {
        _ = try await harness.run("question", context: nil, history: [], search: search) { _ in }
        XCTFail("Rejected tool should never succeed")
      } catch {}
    }
  }
  @MainActor func testPersonalMigration() async throws {
    let url = URL.documentsDirectory.appendingPathComponent("migration-test.json")
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw XCTSkip("Optional private export unavailable")
    }
    defer { try? FileManager.default.removeItem(at: url) }
    let s = await makeStore()
    defer { try? FileManager.default.removeItem(at:s.file) }
    let raw = try Data(contentsOf: url)
    let a = try JSONDecoder().decode(Archive.self, from: raw)
    try s.importStudy(raw)
    XCTAssertEqual(s.data.attempts.count, a.attempts.count)
    XCTAssertEqual(s.data.memory, a.memory)
    XCTAssertEqual(s.data.plan, a.plan)
    XCTAssertThrowsError(try s.importStudy(raw))
    XCTAssertTrue(s.data.memory.values.allSatisfy { s.index[$0.item] != nil })
    print("Imported counts", s.data.attempts.count, s.data.memory.count, s.due.count)
  }
  @MainActor func testLiveAgent() async throws {
    let url = URL.documentsDirectory.appendingPathComponent("live-test.json")
    if FileManager.default.fileExists(atPath: url.path) {
      let keys = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
      try FileManager.default.removeItem(at: url)
      for name in ["DeepSeek", "Exa"] { if let key = keys[name] { try Vault.put(name, key) } }
    } else if ProcessInfo.processInfo.environment["RUN_AGENT_UI"] != "1" {
      throw XCTSkip("Live integration requires explicit opt-in")
    }
    let s = await makeStore()
    let h = Harness(items: s.catalog, plan: Plan(), revision: 0)
    let r = try await h.run(
      "Use the provided search results to create a short B1 reading named Ocean morning, a separate short listening lesson named Ocean sounds, and a vocabulary entry for tide pool. Include 3 comprehension questions for each lesson and change the daily goal to 12. Call propose for everything together.",
      context: nil, history: [], search: "tide pool ocean animals national parks"
    ) { print($0) }
    let batch = try XCTUnwrap(r.draft)
    XCTAssertFalse(r.sources.isEmpty)
    print(
      "Live integration", r.sources.count, batch.items.map(\.kind.rawValue), batch.plan?.daily ?? 0)
    XCTAssertEqual(Set(batch.items.map(\.kind)), Set(Kind.allCases))
    XCTAssertEqual(batch.plan?.daily, 12)
    try s.validate(batch, generated: true)
    var draft = s.data
    draft.pending = batch
    _ = s.save(draft)
    XCTAssertTrue(s.apply(batch, fromAgent: true))
    XCTAssertEqual(s.data.plan.daily, 12)
    let lesson = try XCTUnwrap(batch.items.first(where: { $0.kind == .reading }))
    let h2 = Harness(items: s.catalog, plan: s.data.plan, revision: s.data.revision)
    let change = try await h2.run(
      "Replace this reading with an easier A2 version, keep its title, and update its three questions.",
      context: lesson, history: [], search: ""
    ) { print($0) }
    let update = try XCTUnwrap(change.draft)
    XCTAssertEqual(update.items.first?.id, lesson.id)
    XCTAssertNotEqual(update.items.first?.body, lesson.body)
    try s.validate(update, generated: true)
    s.undo()
    XCTAssertNil(s.index[lesson.id])
    try? FileManager.default.removeItem(at: s.file)
  }
}

extension PracticeTests {
  @MainActor func testStopAndDelayedResponse() async throws {
    let store = await makeStore()
    let client = Client(call: { _, _ in
      try? await Task.sleep(for: .milliseconds(250))
      return ["choices": [["message": ["content": "late"]]]]
    })
    store.agent.input = "A test"
    store.agent.send(store, client: client)
    try await Task.sleep(for: .milliseconds(30))
    store.agent.stop()
    try await Task.sleep(for: .milliseconds(350))
    XCTAssertEqual(store.data.messages.count, 1)
    XCTAssertTrue(store.data.messages[0].user)
    XCTAssertNil(store.data.pending)
    XCTAssertEqual(store.data.revision, 0)
  }
  func testSearchNeverSendsHiddenText() async throws {
    let h = Harness(
      items: [], plan: Plan(), revision: 0,
      client: Client(call: { isWeb, _ in
        XCTAssertFalse(isWeb)
        return [
          "choices": [
            [
              "message": [
                "tool_calls": [
                  [
                    "id": "1",
                    "function": [
                      "name": "web_search", "arguments": "{\"query\":\"private note\"}",
                    ],
                  ]
                ]
              ]
            ]
          ]
        ]
      }))
    do {
      _ = try await h.run(
        "Find news about birds", context: nil, history: [], search: "", autoSearch: true
      ) { _ in }
      XCTFail("Must not query Exa with words outside the request")
    } catch {}
  }
  @MainActor func testLessonEditAndRecovery() async throws {
    let s = await makeStore()
    let original = try XCTUnwrap(s.catalog.first { $0.kind == .listening })
    var changed = original
    changed.body = "I would like to visit the station."
    s.edit {
      $0.answers[original.id] = [1]
      $0.completed.insert(original.id)
    }
    let b = Batch(revision: s.data.revision, items: [changed])
    var a = s.data
    a.pending = b
    _ = s.save(a)
    XCTAssertTrue(s.apply(b, fromAgent: true))
    XCTAssertNil(s.data.answers[original.id])
    XCTAssertFalse(s.data.completed.contains(original.id))
    XCTAssertEqual(s.index[original.id]?.body, changed.body)
    s.undo()
    XCTAssertEqual(s.data.answers[original.id], [1])
    XCTAssertTrue(s.data.completed.contains(original.id))
    XCTAssertEqual(s.index[original.id]?.body, original.body)
    let card = try XCTUnwrap(s.newCards.first)
    var word = card.item
    word.example = "An example"
    let second = Batch(revision: s.data.revision, items: [word])
    a = s.data
    a.pending = second
    _ = s.save(a)
    XCTAssertTrue(s.apply(second, fromAgent: true))
    XCTAssertTrue(
      s.record(
        TaskCard(item: word, mode: .meaning), 3, question: word.title, response: nil,
        answer: word.body, correct: nil))
    let reopened = Store(file: s.file)
    await reopened.start()
    reopened.undo()
    XCTAssertEqual(reopened.index[word.id]?.example, "An example")
    XCTAssertEqual(reopened.data.attempts.count, 1)
    XCTAssertNotNil(reopened.error)
  }
}

extension PracticeTests {
  func testMissingDraftIsRepairedOnce() async throws {
    let h = Harness(
      items: [], plan: Plan(), revision: 0,
      client: Client(call: { _, request in
        guard let forced = request["tool_choice"] as? JSON else {
          return ["choices": [["message": ["content": "Your lesson is in the draft."]]]]
        }
        XCTAssertEqual((forced["function"] as? JSON)?["name"] as? String, "propose")
        let raw =
          #"{"summary":"One word","materials":[{"kind":"word","title":"harbour","body":"港口"}]}"#
        return [
          "choices": [
            [
              "message": [
                "tool_calls": [["id": "1", "function": ["name": "propose", "arguments": raw]]]
              ]
            ]
          ]
        ]
      }))
    let result = try await h.run(
      "Create a vocabulary entry.", context: nil, history: [], search: ""
    ) { _ in }
    XCTAssertEqual(result.draft?.items.first?.title, "harbour")
  }
  func testNoPhantomDraftAfterRetry() async throws {
    let h = Harness(
      items: [], plan: Plan(), revision: 0,
      client: Client(call: { _, _ in
        ["choices": [["message": ["content": "已生成听力，请查看草稿。"]]]]
      }))
    do {
      _ = try await h.run("生成听力", context: nil, history: [], search: "") { _ in }
      XCTFail("Missing data must not be accepted")
    } catch {}
  }
}

extension PracticeTests {
  func testInvalidDraftCannotChangeExistingItem() async throws {
    let original = Material(id: "local", kind: .word, title: "harbour", body: "港口")
    let h = Harness(
      items: [original], plan: Plan(), revision: 0,
      client: Client(call: { _, request in
        let raw =
          #"{"summary":"An edit","materials":[{"id":"local","kind":"word","title":"harbour","body":"edited"}]}"#
        return [
          "choices": [
            [
              "message": [
                "tool_calls": [["id": "1", "function": ["name": "propose", "arguments": raw]]]
              ]
            ]
          ]
        ]
      }))
    do {
      _ = try await h.run("Change a word", context: nil, history: [], search: "") { _ in }
      XCTFail("An unreferenced identifier must not grant edit access")
    } catch {}
  }
}

extension PracticeTests {
  @MainActor func testInterestsAndListIdentity() async throws {
    let s = await makeStore()
    s.edit { $0.plan.interest = "F1" }
    XCTAssertTrue(s.canImport)
    XCTAssertEqual(s.newCards.count, 10)
    XCTAssertTrue(s.newCards.allSatisfy { $0.item.topic == "F1" || $0.item.title.contains("F1") })
    let ai = s.newCards(in: "ai")
    XCTAssertEqual(ai.count, 10)
    for term in ["agent", "harness", "memory"] {
      let id = try XCTUnwrap(s.terms[term])
      let m = try XCTUnwrap(s.index[id])
      XCTAssertNotNil(m.gap)
      XCTAssertTrue(m.example!.lowercased().contains(term))
      XCTAssertFalse(m.firstExample.contains("sales agent"))
    }
    let a = try XCTUnwrap(ai.first)
    let dictation = TaskCard(item: a.item, mode: .dictation)
    for _ in 0..<10 {
      XCTAssertTrue(
        s.record(
          dictation, 1, question: "listen", response: "wrong", answer: a.item.title, correct: false)
      )
    }
    XCTAssertFalse(s.canImport)
    XCTAssertEqual(s.todayWords, [a.item])
    XCTAssertEqual(s.learned, 1)
    XCTAssertFalse(s.newCards(in: "ai").contains { $0.id == a.id })
    XCTAssertEqual(s.notebook([a.item]).first?.mode, .dictation)
    let stats = Activity(s.data, today: s.today)
    XCTAssertEqual(stats.days[s.today], 10)
    XCTAssertEqual(stats.streak, 1)
    s.today = Day.add(s.today, 1)
    XCTAssertEqual(s.learned, 0)
    XCTAssertTrue(s.todayWords.isEmpty)
    XCTAssertEqual(s.due.first?.mode, .dictation)
  }

  @MainActor func testSharedListsAndPlanBeforeImport() async throws {
    let s = await makeStore()
    s.edit { $0.plan.daily = 45 }
    XCTAssertEqual(s.data.revision, 1)
    var a = Archive()
    let m = Material(id: "sample", kind: .word, title: "harbor trial", body: "a test near shore")
    a.revision = 1
    a.materials = [m]
    a.lists = ["North": [m.id], "South": [m.id]]
    try s.importStudy(JSONEncoder().encode(a))
    XCTAssertEqual(s.data.revision, 2)
    XCTAssertEqual(s.data.plan, a.plan)
    let c = try XCTUnwrap(s.newCards(in: "list/North").first)
    XCTAssertEqual(c.item, m)
    XCTAssertEqual(s.newCards(in: "list/South").first?.id, c.id)
    XCTAssertTrue(s.record(c, 3, question: "a", response: nil, answer: "b", correct: nil))
    let after = Store(file: s.file)
    await after.start()
    XCTAssertEqual(after.listMembers("list/North"), [m])
    XCTAssertTrue(after.newCards(in: "list/South").isEmpty)
    XCTAssertFalse(after.canImport)
    XCTAssertEqual(after.learned, 1)
    let words = Array(after.catalog.filter { $0.isTerm }.prefix(11))
    after.startRound(after.notebook(words))
    XCTAssertEqual(after.round?.remaining.first?.item, words[10])
  }

  func testReviewPermissionIsRequired() async {
    let h = Harness(
      items: [], plan: Plan(), revision: 0,
      client: Client(call: { _, request in
        let tools = request["tools"] as? [JSON] ?? []
        XCTAssertFalse(
          tools.contains { ($0["function"] as? JSON)?["name"] as? String == "review_words" })
        return [
          "choices": [
            [
              "message": [
                "tool_calls": [
                  ["id": "1", "function": ["name": "review_words", "arguments": "{}"]]
                ]
              ]
            ]
          ]
        ]
      }), reviewIDs: ["secret"])
    do {
      _ = try await h.run("Say hello", context: nil, history: [], search: "") { _ in }
      XCTFail("Unapproved access")
    } catch {
      XCTAssertTrue(
        error.localizedDescription.contains("Review access")
          || error.localizedDescription.contains("复习词"))
    }
  }

  func testReadingOnlyActivityAndFocus() {
    var archive = Archive()
    archive.exerciseDays = ["2026-12-18": 1, "2026-12-19": 3]
    XCTAssertEqual(Activity(archive, today: "2026-12-19").streak, 2)
    XCTAssertEqual(Activity(archive, today: "2026-12-20").streak, 2)
    XCTAssertEqual(Activity(archive, today: "2026-12-21").streak, 0)
    let clock = FocusClock(end: 100, paused: 0)
    XCTAssertEqual(clock.left(40), 60)
    XCTAssertEqual(clock.left(101), 0)
    XCTAssertEqual(FocusClock(end: 0, paused: 20).left(102), 20)
  }
}

extension PracticeTests {
  @MainActor func testFileImportAtomicity() async throws {
    let s = await makeStore()
    let file = Data(
      #"{"name":"F1","words":[{"word":"session","meaning":"keep original"},{"word":"fast sector test","meaning":"a quick lap segment"}]}"#
        .utf8)
    let imported = try LessonFile(raw: file, filename: "demo.json", revision: 0, kind: .word)
    let original = s.terms["session"]
    try s.importLessons(imported)
    XCTAssertEqual(s.listMembers("list/F1").count, 2)
    XCTAssertEqual(s.listMembers("list/F1").first?.id, original)
    XCTAssertEqual(s.data.materials.count, 1)
    XCTAssertThrowsError(try s.importLessons(imported))
    let doc = try LessonFile(
      raw: Data("# Last lap\nOne lap to go.".utf8), filename: "lap.md", revision: 1,
      kind: .listening)
    try s.importLessons(doc)
    XCTAssertEqual(s.data.materials.first?.kind, .listening)
    XCTAssertThrowsError(
      try LessonFile(raw: Data("bad".utf8), filename: "list.json", revision: 2, kind: .reading))
    XCTAssertEqual(s.data.revision, 2)
  }
}
extension PracticeTests {
  @MainActor func testAgentListRestoresOnUndo() async throws {
    let s = await makeStore()
    let items = [
      Material(kind: .word, title: "race-day entry", body: "a race registration", topic: "F1"),
      Material(kind: .word, title: "track marker test", body: "a trial", topic: "F1"),
    ]
    let batch = Batch(revision: 0, items: items)
    var started = s.data
    started.pending = batch
    XCTAssertTrue(s.save(started))
    XCTAssertTrue(s.apply(batch, fromAgent: true))
    XCTAssertEqual(s.listMembers("list/F1"), items)
    let opened = Store(file: s.file)
    await opened.start()
    XCTAssertEqual(opened.listMembers("list/F1"), items)
    opened.undo()
    XCTAssertTrue(opened.listMembers("list/F1").isEmpty)
    XCTAssertNil(opened.terms["race-day entry"])
  }
}
extension PracticeTests {
  @MainActor func testTopicBoundariesAndPriority() async throws {
    let s = await makeStore()
    for t in ["ai", "人工智能"] {
      for term in ["train", "failure", "maintenance", "available"] {
        XCTAssertFalse(s.matches(Material(kind: .word, title: term, body: ""), [t]))
      }
      s.edit { $0.plan.interest = t }
      XCTAssertNotEqual(s.pick(.listening)?.id, "audio-last-train")
      XCTAssertEqual(s.pick(.reading)?.topic, "Browser agents")
    }
    s.edit { $0.plan.interest = "Music" }
    XCTAssertEqual(s.pick(.listening)?.title, "Before the doors open")
  }
  func testAnswerHiddenInQuestion() {
    XCTAssertEqual(
      Material(kind: .word, title: "work out", body: "锻炼", hint: "work out").clue, "锻炼")
    XCTAssertEqual(
      Material(kind: .word, title: "agent", body: "智能体", hint: "an agent that uses tools").clue,
      "智能体")
    XCTAssertEqual(
      Material(kind: .word, title: "art", body: "a creative part of life").clue,
      "a creative part of life")
  }
}

extension PracticeTests {
  func testAdviceDoesNotForceADraft() async throws {
    let h = Harness(
      items: [], plan: Plan(), revision: 0,
      client: Client(call: { _, request in
        XCTAssertNil(request["tool_choice"])
        return ["choices": [["message": ["content": "Start small and review your changes."]]]]
      }))
    for query in [
      "What's the best way to build vocabulary?", "How do I create a study plan for IELTS?",
      "如何生成适合我的听力材料？",
    ] {
      let reply = try await h.run(query, context: nil, history: [], search: "") { _ in }
      XCTAssertNil(reply.draft)
    }
    XCTAssertEqual("It’s time.".answerKey, "it's time".answerKey)
  }

  @MainActor func testGoalChangesRecommendations() async throws {
    let s = await makeStore()
    s.edit { $0.plan.goal = "explain my product" }
    XCTAssertEqual(s.newCards.first?.item.topic, "Developer GTM")
    s.edit {
      $0.plan.goal = "参加商务会议"
      $0.plan.interest = "F1"
      $0.plan.daily = 1
    }
    XCTAssertEqual(s.newCards.count, 1)
    XCTAssertTrue(s.newCards.first?.item.topic?.contains("Business") == true)
    s.edit {
      $0.plan.goal = "准备去英国旅行"
      $0.plan.interest = "音乐"
    }
    XCTAssertEqual(s.pick(.listening)?.topic, "Travel")
  }

  @MainActor func testMigrationRetainsEditedBuiltin() async throws {
    let s = await makeStore()
    var m = try XCTUnwrap(s.newCards.first?.item)
    var copy = Archive()
    copy.revision = 1
    let title = m.title
    m.title = "different topic"
    copy.materials = [m]
    XCTAssertThrowsError(try s.importStudy(JSONEncoder().encode(copy)))
    m.title = title
    m.example = "We began our session together."
    copy.materials = [m]
    try s.importStudy(JSONEncoder().encode(copy))
    let again = Store(file: s.file)
    await again.start()
    XCTAssertEqual(again.index[m.id]?.example, m.example)
    XCTAssertEqual(again.catalog.filter { $0.id == m.id }.count, 1)
  }
}

extension PracticeTests {
  @MainActor func testLiveCourse() async throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else {
      throw XCTSkip("Opt in for DeepSeek")
    }
    let t = Tutor()
    let plan = try await t.outline(
      "I need six weeks of practice introducing my product to developers on Tuesdays and Thursdays, 20 minutes per session. I enjoy motor racing.",
      "B1")
    XCTAssertEqual(plan.units.count, 6)
    XCTAssertEqual(Set(plan.weekdays), [3, 5])
    XCTAssertEqual(plan.minutes, 20)
    let l = try XCTUnwrap(plan.calendar(from: Day.key()).first)
    let recipe = Recipe(
      day: l.day, minutes: 10, count: 1, topic: "racing", target: "save time", support: "voice",
      level: "B1")
    let p = try await t.packet(plan, l, recipe, prior: [])
    XCTAssertTrue(p.valid(recipe))
    let brief = try XCTUnwrap(
      PhotoBrief.plan(
        topic: recipe.topic, context: p.title + " " + p.read.text, hint: p.photoSubject))
    print(
      "Course photo selection", brief.subject, brief.preferred, "hint present",
      p.photoSubject != nil)
    let e = Evidence(
      lesson: l.id, date: l.day, at: Date(), kind: .transfer, mode: .typed, hint: 0,
      question: "Can you tell me how a new tool could save time?",
      answer: "It helps me finish the same job in half the time.", phrase: p.phrase)
    let reply = try await t.feedback(e, p)
    XCTAssertTrue(reply.pass)
    print("Course integration", plan.units.count, p.title, reply.result)
  }
}

extension PracticeTests {
  func testScheduleBudgetAndSupport() {
    var p = CourseFixtures.plan
    p.units = Array(repeating: "Explain a product", count: 6)
    p.weekdays = [3, 5]
    let day = "2026-12-22"
    var c = Course(plan: p, sessions: p.calendar(from: day))
    XCTAssertEqual(c.sessions.count, 12)
    XCTAssertEqual(c.current?.day, day)
    c.schedule("2026-12-24")
    XCTAssertEqual(c.sessions[1].day, "2026-12-29")
    XCTAssertTrue(c.sessions[1].check)
    c.sessions[0].finished = "2026-12-24"
    let old = c.sessions[0]
    c.schedule("2026-12-29", skip: true)
    XCTAssertEqual(c.sessions[0], old)
    XCTAssertEqual(Set(c.sessions.map(\.day)).count, 12)
    c.specialDay = c.current!.day
    c.minutes = 5
    XCTAssertEqual(c.budget(c.specialDay, 16).extra, 5)
    c.update { $0.step = 2 }
    XCTAssertEqual(c.budget(c.specialDay, 16).cards, 4)
    XCTAssertEqual(c.budget(c.specialDay, 16).lesson, 3)
    XCTAssertEqual(c.budget(Day.add(c.specialDay, 1), 16).minutes, 20)
    let id = c.current!.id
    func add(_ mode: Delivery, _ correct: Bool, _ hint: Int = 0) {
      c.evidence.append(
        Evidence(
          lesson: id, date: c.specialDay, at: Date(), kind: .transfer, mode: mode, hint: hint,
          question: "How?", answer: "No", phrase: "save time", correct: correct))
    }
    add(.voice, false)
    XCTAssertNil(c.weakness(c.specialDay))
    add(.voice, false)
    add(.typed, true)
    add(.corrected, true)
    c.minutes = 25
    XCTAssertEqual(c.recipe(c.specialDay, 0).support, "voice")
    XCTAssertEqual(c.recipe(c.specialDay, 0).count, 1)
    c.adapt = false
    XCTAssertEqual(c.recipe(c.specialDay, 0).count, 3)
    c.adapt = true
    add(.voice, true)
    XCTAssertNil(c.weakness(c.specialDay))
    XCTAssertTrue(c.recent(Day.add(c.specialDay, 7)).isEmpty)
  }
  @MainActor func testCourseRestartAndPrivacy() async throws {
    let s = await makeStore()
    s.edit {
      $0.messages = [Message(user: true, text: "private-message")]
      $0.notes["secret"] = "private-notes"
    }
    var payloads = [String]()
    s.tutor = Tutor(
      client: Client(call: { exa, body in
        XCTAssertFalse(exa)
        payloads.append(try Harness.json(body))
        return try await CourseFixtures.client.call(exa, body)
      }))
    s.proposeCourse("Help me demo a product")
    await s.coachJob?.value
    let p = try XCTUnwrap(s.proposal)
    s.accept(p, p.calendar(from: s.today))
    await s.coachJob?.value
    let first = try XCTUnwrap(s.course?.current)
    let lesson = try XCTUnwrap(first.packet)
    XCTAssertTrue(lesson.valid(first.recipe!))
    s.adjust {
      $0.update {
        $0.step = 1
        $0.transcript = true
      }
    }
    s.choose(first.id, 0)
    s.choose(first.id, 2)
    XCTAssertEqual(s.course?.evidence.count, 1)
    XCTAssertFalse(s.course!.evidence[0].independent)
    s.adjust {
      $0.update {
        $0.step = 3
        $0.hint = 2
      }
    }
    let e = Evidence(
      lesson: first.id, date: s.today, at: Date(), kind: .first, mode: .typed, hint: 2,
      question: lesson.prompt, answer: "It save time.", phrase: lesson.phrase)
    s.evaluate(e)
    s.evaluate(e)
    await s.coachJob?.value
    XCTAssertEqual(payloads.count, 3)
    XCTAssertFalse(payloads.joined().contains("private-"))
    let restored = Store(file: s.file)
    await restored.start()
    XCTAssertEqual(restored.course, s.course)
    XCTAssertEqual(restored.course?.current?.step, 4)
    XCTAssertEqual(restored.course?.evidence.last?.hint, 2)
    XCTAssertTrue(restored.data.attempts.isEmpty && restored.data.memory.isEmpty)
    XCTAssertFalse(restored.canImport)
    let empty = await makeStore()
    var incoming = Archive()
    incoming.revision = 1
    incoming.course = s.course
    XCTAssertThrowsError(try empty.importStudy(JSONEncoder().encode(incoming)))
    XCTAssertNil(empty.course)
  }
  @MainActor func testCourseCancellationRecoveryAndRecall() async throws {
    let s = await makeStore()
    let c = CourseFixtures.yesterday(s.today)
    s.recordCourse(c)
    let r = c.queue[0]
    let now = Date()
    XCTAssertFalse(r.available(r.day, Day.date(Day.add(r.day, -1))!.addingTimeInterval(120)))
    XCTAssertFalse(r.available(Day.add(r.day, -1), now))
    XCTAssertTrue(r.available(r.day, now))
    let packet = CourseFixtures.lesson
    let e = Evidence(
      lesson: r.lesson, date: s.today, at: now, kind: .transfer, mode: .typed, hint: 0,
      question: packet.transfer, answer: "It makes planning faster.", phrase: packet.phrase)
    s.tutor.client = Client(call: { exa, body in
      try? await Task.sleep(for: .milliseconds(100))
      return try await CourseFixtures.client.call(exa, body)
    })
    s.evaluate(e)
    let task = s.coachJob
    s.cancelCoach()
    await task?.value
    XCTAssertEqual(s.course?.pending?.id, e.id)
    XCTAssertEqual(s.course?.queue.count, 1)
    let restored = Store(file: s.file)
    await restored.start()
    restored.tutor.client = CourseFixtures.client
    restored.evaluate(try XCTUnwrap(restored.course?.pending))
    await restored.coachJob?.value
    restored.evaluate(e)
    XCTAssertEqual(restored.course?.evidence.count, 2)
    XCTAssertEqual(restored.course?.queue.count, 0)
    restored.adjust { $0.exclude($0.evidence.last!, s.today, now) }
    XCTAssertEqual(restored.course?.queue.count, 1)
    XCTAssertEqual(restored.course?.recent(s.today).count, 1)
  }
  @MainActor func testCourseTimingAndValidation() async throws {
    let s = await makeStore()
    let p = CourseFixtures.plan
    s.tutor.client = CourseFixtures.client
    s.accept(p, p.calendar(from: s.today))
    let task = s.coachJob
    s.today = Day.add(s.today, 1)
    await task?.value
    XCTAssertNil(s.course?.current?.packet)
    let recipe = Recipe(
      day: s.today, minutes: 20, count: 2, topic: "", target: "wrong phrase", support: "",
      level: "B1")
    XCTAssertFalse(CourseFixtures.lesson.valid(recipe))
    let quiz = CourseQuiz(
      text: "Our team saved time by using an app.", question: "Why?", choices: ["No", "no", "Yes"],
      answer: 2, quote: "invented evidence")
    XCTAssertFalse(quiz.valid)
    XCTAssertEqual(VoiceNote.mode("I can", ""), .typed)
    XCTAssertEqual(VoiceNote.mode("I can", "I can't"), .corrected)
    XCTAssertEqual(VoiceNote.mode("I can", "I can"), .voice)
  }
}

extension PracticeTests {
  @MainActor func testAdaptationActuallyPreparesNextLesson() async throws {
    let s = await makeStore()
    var c = CourseFixtures.yesterday(s.today)
    let old = c.sessions[0]
    c.auto = true
    var miss = c.evidence[0]
    miss.id = UUID()
    c.evidence.append(miss)
    c.plan.interest = "Astronomy"
    s.recordCourse(c)
    var requests = 0
    s.tutor.client = Client(call: { exa, body in
      requests += 1
      let messages = try XCTUnwrap(body["messages"] as? [JSON])
      let user = try XCTUnwrap(messages.last?["content"] as? String)
      let input = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(user.utf8)) as? JSON)
      XCTAssertEqual(input["target"] as? String, "save time")
      XCTAssertEqual(input["topic"] as? String, "Astronomy")
      XCTAssertEqual(input["count"] as? Int, 1)
      let p = CourseFixtures.lesson
      let lesson = Packet(
        title: "A telescope app", terms: [p.terms[0]], listen: p.listen, read: p.read,
        prompt: p.prompt, hints: p.hints, transfer: p.transfer)
      return ["choices": [["message": ["content": try Harness.encode(lesson)]]]]
    })
    s.wakeCourse()
    s.wakeCourse()
    await s.coachJob?.value
    s.wakeCourse()
    XCTAssertEqual(requests, 1)
    XCTAssertEqual(s.course?.current?.recipe?.support, "typed")
    XCTAssertEqual(s.course?.current?.packet?.terms.count, 1)
    XCTAssertEqual(s.course?.sessions[0], old)
    XCTAssertEqual(s.course?.evidence.count, 2)
  }
  @MainActor func testVoiceRecallsRequireUnassistedSpeech() {
    let day = Day.key()
    var c = CourseFixtures.yesterday(day)
    let original = c.queue[0]
    c.queue = [
      Revisit(
        source: original.source, lesson: original.lesson, spoken: true, day: day, earliest: Date())
    ]
    for (n, choice) in [(Delivery.typed, 0), (.corrected, 0), (.voice, 3), (.voice, 0)].enumerated()
    {
      let date = Day.add(day, n)
      let e = Evidence(
        lesson: original.lesson, date: date, at: Date(), kind: .transfer, mode: choice.0,
        hint: choice.1, question: "Why?", answer: "It makes work faster.", phrase: "save time",
        correct: true)
      c.pending = e
      c.resolve(e, date, Date())
      c.resolve(e, date, Date())
      XCTAssertEqual(c.evidence.count, n + 2)
      XCTAssertEqual(c.evidence.last?.meetsMode, choice.0 == .voice)
      XCTAssertEqual(c.queue.count, n == 3 ? 0 : 1)
    }
  }
  @MainActor func testVoicePlaybackAndDeletion() throws {
    let note = VoiceNote()
    try FileManager.default.createDirectory(
      at: VoiceNote.directory, withIntermediateDirectories: true)
    let url = VoiceNote.directory.appendingPathComponent("synthetic.caf")
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
    let samples = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4000))
    samples.frameLength = 4000
    for i in 0..<4000 { samples.floatChannelData![0][i] = 0 }
    try AVAudioFile(forWriting: url, settings: format.settings).write(from: samples)
    note.clip = try Data(contentsOf: url)
    note.play()
    XCTAssertTrue((note.player?.duration ?? 0) > 0)
    note.reset()
    XCTAssertNil(note.clip)
    XCTAssertNil(note.player)
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
  }
}

extension PracticeTests {
  @MainActor func testCachedCourseSurvivesReplacementAndExposure() async throws {
    let s = await makeStore()
    var c = CourseFixtures.yesterday(s.today)
    c.update { $0.packet = CourseFixtures.lesson }
    c.plan.interest = "music"
    s.recordCourse(c)
    s.tutor.client = Client(call: { _, _ in throw URLError(.notConnectedToInternet) })
    s.wakeCourse(manual: true, replace: true)
    await s.coachJob?.value
    XCTAssertFalse(s.coachError.isEmpty)
    XCTAssertEqual(s.course?.current?.packet, CourseFixtures.lesson)
    s.adjust { $0.queue[0].paused = true }
    XCTAssertTrue(s.course!.due(s.today).isEmpty)
    s.adjust { $0.queue[0].paused = false }
    XCTAssertEqual(s.course!.due(s.today).count, 1)
    s.adjust { $0.exposed("Save time", s.today, Date()) }
    XCTAssertTrue(s.course!.due(s.today).isEmpty)
    XCTAssertEqual(s.course?.queue.first?.day, Day.add(s.today, 1))
    let note = VoiceNote()
    note.transcript = "Original text"
    note.reset(keepTranscript: true)
    XCTAssertEqual(VoiceNote.mode("edited", note.transcript), .corrected)
  }
}

extension PracticeTests {
  @MainActor func testInvalidLessonRepairIsBounded() async throws {
    var calls = 0
    let s = await makeStore()
    let p = CourseFixtures.plan
    s.tutor.client = Client(call: { exa, body in
      calls += 1
      XCTAssertFalse(exa)
      if calls == 2 {
        XCTAssertEqual((body["messages"] as? [JSON])?.count, 4)
        return try await CourseFixtures.client.call(exa, body)
      }
      return ["choices": [["message": ["content": "{}"]]]]
    })
    s.accept(p, p.calendar(from: s.today))
    await s.coachJob?.value
    XCTAssertEqual(calls, 2)
    XCTAssertNotNil(s.course?.current?.packet)
    let cached = s.course
    s.wakeCourse(manual: true, replace: true)
    await s.coachJob?.value
    XCTAssertEqual(calls, 4)
    XCTAssertFalse(s.coachError.isEmpty)
    XCTAssertEqual(cached, s.course)
  }
}

extension PracticeTests {
  func testLiveLearnerTools() throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else {
      throw XCTSkip("Requires live DeepSeek")
    }
    // Keep the long-running tool scenario off XCTest's async error observation stack.
    let done = expectation(description: "Live study tools")
    let job = Task { @MainActor in
      defer { done.fulfill() }
      do { try await self.liveToolScenarios() } catch { XCTFail("Live study tools: \(error)") }
    }
    wait(for: [done], timeout: 240)
    job.cancel()
  }
  @MainActor private func liveToolScenarios() async throws {
    let s = await makeStore()
    s.setSource("ielts")
    let reading = try XCTUnwrap(s.pick(.reading))
    let original = try XCTUnwrap(s.newCards.first)
    XCTAssertTrue(
      s.record(original, 1, question: "Recall", response: nil, answer: "answer", correct: false))
    s.today = Day.add(s.today, 1)
    s.testingCalendar = true
    let attempts = s.data.attempts.count
    let date = s.data.memory[original.id]?.due
    XCTAssertEqual(s.due.count, 1)
    let cases = [
      ("我想学 F1 的词", "set_sources"), ("F1 只学两周，七成 F1 三成雅思，然后回到雅思", "set_sources"),
      ("今天只有 10 分钟", "today_minutes"), ("我不追 F1 了，换成湖人", "follow_topic"),
      ("这些文章太难了", "simplify_material"), ("下周要和《使命召唤》的队友语音，教我怎么报点", "speaking_drill"),
      ("怎样建适合我的词库", ""),
    ]
    for (i, pair) in cases.enumerated() {
      let engine = StudyTools(s, pair.0, reference: i == 4 ? reading : nil)
      do {
        let result = try await engine.run()
        let checkpoint = XCTAttachment(
          string: pair.0 + "\n" + engine.log.joined(separator: ", ") + "\n" + result.message.text)
        checkpoint.name = "Request \(i+1)"
        checkpoint.lifetime = .keepAlways
        add(checkpoint)
        if i == 6 {
          XCTAssertNil(result.batch)
          return
        }
        guard let b = result.batch else {
          XCTFail("Request \(i): \(result.message.text.prefix(140))")
          continue
        }
        XCTAssertTrue(b.change?.operations.contains(pair.1) == true, "\(i) \(engine.log)")
        if pair.1 == "follow_topic" {
          XCTAssertEqual(b.change?.confirm, true)
          XCTAssertFalse(s.stageResult(b, fromAgent: false))
          var review = s.data
          review.pending = b
          XCTAssertTrue(s.save(review))
          XCTAssertTrue(s.apply(b,fromAgent:true))
        } else {
          XCTAssertEqual(b.change?.confirm, false)
          XCTAssertTrue(s.stageResult(b, fromAgent: false, record: result.message))
        }
        switch i {
        case 0:
          XCTAssertGreaterThan(s.schedule.main, 0)
          XCTAssertNil(s.learner.blend?.until)
          XCTAssertEqual(s.learner.blend?.share, 100)
          XCTAssertEqual(s.schedule.other, 0)
          XCTAssertEqual(s.learner.source, "ielts")
          XCTAssertTrue(
            s.dailySource.lowercased().contains("f1")
              || s.dailySource.lowercased().contains("formula"))
        case 1:
          XCTAssertEqual(s.schedule.main, 7)
          XCTAssertEqual(s.schedule.other, 3)
          XCTAssertEqual(s.learner.blend?.until, Day.add(s.today, 14))
          XCTAssertEqual(s.learner.source, "ielts")
        case 2: XCTAssertEqual(s.availableMinutes, 10)
        case 3:
          XCTAssertNil(s.learner.blend)
          XCTAssertTrue(
            s.data.plan.interest.contains("湖人")
              || s.data.plan.interest.lowercased().contains("lakers"))
        case 4:
          XCTAssertEqual(s.index[reading.id], reading)
          XCTAssertEqual(b.items.first?.kind, .reading)
        case 5: XCTAssertFalse(s.learner.drills.isEmpty)
        default: break
        }
        XCTAssertEqual(s.data.attempts.count, attempts)
        XCTAssertEqual(s.data.memory[original.id]?.due, date)
        XCTAssertEqual(s.data.plan.total, 3000)
        XCTAssertEqual(s.due.count, 1)
      } catch { XCTFail("Request \(i) \(engine.log) \(error)") }
    }
  }
}
extension PracticeTests {
  @MainActor func testPartialBlendAndRestoration() async throws {
    let s = await makeStore()
    let start = s.today
    s.setSource("ielts")
    let engine = StudyTools(
      s, "Focus on F1 for two weeks, 70% F1 and 30% IELTS, then return to IELTS",
      client: CourseFixtures.actions)
    let result = try await engine.run()
    let b = try XCTUnwrap(result.batch)
    XCTAssertTrue(s.stageResult(b, fromAgent: false))
    XCTAssertFalse(s.stageResult(b, fromAgent: false))
    XCTAssertEqual(s.schedule.main, 7)
    let first = try XCTUnwrap(s.schedule.cards.first)
    XCTAssertTrue(s.record(first, 1, question: "q", response: nil, answer: "a", correct: false))
    XCTAssertEqual(s.schedule.main, 6)
    XCTAssertEqual(s.schedule.other, 3)
    XCTAssertEqual(Set(s.schedule.cards.map { $0.item.id }).count, 9)
    s.undo()
    XCTAssertEqual(s.data.attempts.count, 1)
    XCTAssertEqual(s.dailySource, "list/F1")
    s.today = Day.add(start, 13)
    XCTAssertEqual(s.dailySource, "list/F1")
    s.today = Day.add(start, 14)
    XCTAssertEqual(s.dailySource, "ielts")
    XCTAssertTrue(s.schedule.cards.allSatisfy { $0.item.id != first.item.id })
  }
  @MainActor func testEncounterDoesNotGrade() async throws {
    let s = await makeStore()
    let e = try XCTUnwrap(DictionaryEntry.find("running"))
    s.setSource("ielts")
    for _ in 0..<3 { s.markWord(e, sentence: "They are running.", known: false, automatic: true) }
    XCTAssertEqual(s.encountered.count, 1)
    XCTAssertTrue(s.data.attempts.isEmpty && s.data.memory.isEmpty)
    s.markWord(e, sentence: "", known: true)
    s.markWord(e, sentence: "", known: false, automatic: true)
    XCTAssertTrue(s.encountered.isEmpty)
    s.markWord(e, sentence: "", known: false)
    let card = try XCTUnwrap(s.encountered.first)
    XCTAssertTrue(s.record(card, 2, question: "q", response: nil, answer: "a", correct: nil))
    XCTAssertTrue(s.encountered.isEmpty)
    s.markWord(e, sentence: "", known: false, automatic: true)
    XCTAssertTrue(s.encountered.isEmpty)
    XCTAssertNotNil(s.data.memory[card.id])
  }
  @MainActor func testMixedApprovalAndConflict() async throws {
    let s = await makeStore()
    let h = StudyTools(s, "Correct I has it and set the goal to 4000")
    _ = try await h.stage(
      "correct_expression",
      ["original": "I has it", "corrected": "I have it", "reason": "Subject agreement"])
    _ = try await h.stage("update_plan", ["total": 4000])
    let b = try XCTUnwrap(h.finish("", true).batch)
    XCTAssertFalse(s.stageResult(b, fromAgent: false))
    XCTAssertTrue(s.encountered.isEmpty)
    XCTAssertEqual(s.data.plan.total, 3000)
    var a = s.data
    a.pending = b
    XCTAssertTrue(s.save(a))
    XCTAssertTrue(s.apply(b, fromAgent: true))
    XCTAssertEqual(s.encountered.count, 1)
    XCTAssertEqual(s.data.plan.total, 4000)
    s.undo()
    XCTAssertTrue(s.encountered.isEmpty)
    XCTAssertEqual(s.data.plan.total, 3000)
    let later = StudyTools(s, "Today only 10 minutes")
    _ = try await later.stage("today_minutes", ["minutes": 10])
    let draft = try XCTUnwrap(later.finish("", true).batch)
    s.today = Day.add(s.today, 1)
    XCTAssertFalse(s.stageResult(draft, fromAgent: false))
    XCTAssertNil(s.availableMinutes)
  }
  @MainActor func testScopedAccessAndInjection() async throws {
    let s = await makeStore()
    s.edit {
      $0.messages = [
        Message(user: false, text: "SECRET_A", localOnly: true),
        Message(user: true, text: "LEGACY_B"),
      ]
    }
    let c = Client(call: { web, body in
      XCTAssertFalse(web)
      let payload = try Harness.json(body)
      XCTAssertFalse(payload.contains("SECRET_A"))
      XCTAssertFalse(payload.contains("LEGACY_B"))
      return ["choices": [["message": ["content": "You can use spaced repetition."]]]]
    })
    let advice = StudyTools(s, "How do I learn?", client: c)
    let answer = try await advice.run()
    XCTAssertNil(answer.batch)
    let search = StudyTools(s, "Find an article about F1", search: true, client: c)
    do {
      try await search.fetch("SECRET_A")
      XCTFail()
    } catch {}
    for h in [advice, search] {
      do {
        _ = try await h.stage("follow_topic", ["topic": "invalid"])
        XCTFail()
      } catch {}
    }
    XCTAssertEqual(s.data.plan.interest, "")
  }
  @MainActor func testFollowedSources() async throws {
    let s = await makeStore()
    s.edit { $0.plan.interest = "Lakers" }
    var webCalls = 0
    s.tutor.client = Client(call: { web, body in
      if web {
        webCalls += 1
        XCTAssertEqual(body["query"] as? String, "Lakers")
        return [
          "results": [
            [
              "url": "https://www.nba.com/lakers", "title": "Lakers",
              "highlights": ["The basketball team practises before a game."],
            ] as JSON
          ]
        ]
      }
      let quiz = Quiz(
        question: "What sport?", choices: ["Basketball", "Baseball", "Tennis"], answer: 0,
        reason: "It says basketball.")
      let lesson: JSON = [
        "title": "At practice", "body": "The basketball team practises together before a game.",
        "hint": "练习",
        "quiz": try JSONSerialization.jsonObject(
          with: JSONEncoder().encode([
            quiz,
            Quiz(
              question: "What do the players practise?", choices: quiz.choices, answer: 0,
              reason: quiz.reason),
            Quiz(question: "Which game?", choices: quiz.choices, answer: 0, reason: quiz.reason),
          ])),
      ]
      return ["choices": [["message": ["content": try Harness.json(lesson)]]]]
    })
    s.refreshTopic()
    XCTAssertEqual(webCalls, 0)
    s.followDaily(true)
    await s.feedJob?.value
    XCTAssertEqual(s.feedError, "")
    XCTAssertEqual(s.data.materials.first?.sources?.count, 1)
    XCTAssertEqual(s.learner.refreshed, s.today)
    s.refreshTopic()
    await s.feedJob?.value
    XCTAssertEqual(webCalls, 1)
    s.edit { $0.plan.interest = "F1" }
    XCTAssertNil(s.learner.watch)
  }
}
extension PracticeTests {
  @MainActor func testAutomaticRefillOnlyForApprovedFocus() async throws {
    let s = await makeStore()
    s.testingCalendar = true
    let session = StudyTools(
      s, "I want to learn rowing vocabulary for two days then return to IELTS.")
    _ = try await session.stage(
      "focus_vocabulary",
      [
        "topic": "Rowing", "days": 2, "after": "ielts",
        "words": [
          [
            "english": "catch position", "chinese": "入水姿势",
            "example": "Start at the catch position.",
          ]
        ],
      ])
    let b = try XCTUnwrap(session.finish("", false).batch)
    XCTAssertTrue(s.stageResult(b, fromAgent: false))
    var requests = 0
    s.tutor.client = Client(call: { web, body in
      requests += 1
      XCTAssertFalse(web)
      let text = try Harness.json(body)
      XCTAssertTrue(text.contains("Rowing"))
      XCTAssertTrue(text.contains("catch position"))
      let terms = [
        "coxswain", "stroke rate", "scull", "double sculls", "finish line", "rowing shell",
        "oarlock", "blade angle", "stroke seat", "stern pair",
      ]
      let content = try Harness.json([
        "words": terms.map {
          ["english": $0, "chinese": "赛艇术语", "example": "The coach explained \($0)."]
        }
      ])
      return ["choices": [["message": ["content": content]]]]
    })
    s.restock()
    XCTAssertEqual(requests, 0)
    s.refillConsent(true)
    await s.refillJob?.value
    XCTAssertEqual(s.refillError, "")
    XCTAssertEqual(s.schedule.main, 10)
    XCTAssertEqual(s.learner.blend?.lastRefill, s.today)
    s.restock()
    XCTAssertEqual(requests, 1)
    s.today = Day.add(s.today, 2)
    s.restock()
    XCTAssertEqual(requests, 1)
    XCTAssertEqual(s.dailySource, "ielts")
  }
  @MainActor func testMinutesAreNotResetPerRound() async throws {
    let s = await makeStore()
    let h = StudyTools(s, "Today only five minutes")
    _ = try await h.stage("today_minutes", ["minutes": 5])
    let batch = try XCTUnwrap(h.finish("", false).batch)
    XCTAssertTrue(s.stageResult(batch, fromAgent: false))
    XCTAssertEqual(s.schedule.cards.count, 5)
    for card in s.schedule.cards {
      XCTAssertTrue(s.record(card, 3, question: "q", response: nil, answer: "a", correct: true))
    }
    XCTAssertTrue(s.schedule.cards.isEmpty)
    XCTAssertEqual(s.quota, 10)
    s.today = Day.add(s.today, 1)
    XCTAssertNil(s.availableMinutes)
    XCTAssertEqual(s.schedule.cards.count, 10)
  }
}
extension PracticeTests {
  @MainActor func testDismissedReferenceDoesNotReturnOnFailure() async throws {
    let s = await makeStore()
    let session = s.agent
    session.context = try XCTUnwrap(s.pick(.reading))
    session.input = "Simplify this article."
    session.shareReviews = true
    session.search = true
    session.keywords = "sports"
    session.send(
      s,
      client: Client(call: { _, _ in
        try await Task.sleep(for: .milliseconds(50))
        throw Problem("Offline")
      }))
    session.scope = UUID()
    for _ in 0..<100 where !session.status.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertFalse(session.failure.isEmpty)
    XCTAssertNil(session.context)
    XCTAssertFalse(session.shareReviews)
    XCTAssertFalse(session.search)
    XCTAssertTrue(session.keywords.isEmpty)
    XCTAssertNil(s.data.pending)
    XCTAssertEqual(s.data.revision, 0)
  }
}
extension PracticeTests {
  @MainActor func testPlainFocusRejectsInventedSettings() async throws {
    let s = await makeStore()
    s.setSource("toefl")
    let h = StudyTools(s, "我想学 F1 的词")
    _ = try await h.stage(
      "focus_vocabulary", ["topic": "F1", "after": "ielts", "percent": 70, "days": 14])
    let b = try XCTUnwrap(h.finish("", false).batch)
    XCTAssertTrue(s.stageResult(b, fromAgent: false))
    XCTAssertEqual(s.schedule.main, 10)
    XCTAssertEqual(s.schedule.other, 0)
    XCTAssertNil(s.learner.blend?.until)
    XCTAssertEqual(s.learner.source, "toefl")
    let builtIn = StudyTools(s, "I want to learn AI vocabulary.")
    _ = try await builtIn.stage(
      "focus_vocabulary",
      [
        "topic": "AI",
        "words": [
          [
            "english": "training corpus", "chinese": "训练语料",
            "example": "They prepare a training corpus.",
          ]
        ],
      ])
    XCTAssertTrue(s.stageResult(try XCTUnwrap(builtIn.finish("", false).batch), fromAgent: false))
    XCTAssertEqual(s.dailySource, "ai")
    XCTAssertNil(s.data.lists?["AI"])
  }
}

extension PracticeTests {
  func testPhotoLookupOnline() async throws {
    guard ProcessInfo.processInfo.environment["RUN_PHOTO_SEARCH"] == "1" else {
      throw XCTSkip("Requires public Wikimedia network access")
    }
    let brief = PhotoBrief(subject: "mclaren", search: "McLaren MCL40", year: 2026, preferred: "")
    let result = try await PhotoSearch.fetch(PhotoSearch.endpoint(brief), image: false)
    let candidates = try PhotoSearch.parse(result, for: brief)
    print("Photo candidates", candidates.count)
    XCTAssertFalse(candidates.isEmpty)
    for c in candidates.prefix(4) {
      do {
        let bytes = try await PhotoSearch.download(c)
        guard let image = PhotoAnalysis.decode(bytes) else {
          print("Rejected size", bytes.count)
          continue
        }
        print("Photo downloaded", c.credit.title, bytes.count, PhotoAnalysis.sharpness(image))
        if let credit = PhotoAnalysis.inspect(image, credit: c.credit) {
          print("Photo accepted", credit.title, credit.focusX, credit.focusY)
          return
        }
      } catch { print("Photo network", error) }
    }
    XCTFail("No usable McLaren racing photo")
  }
}

extension PracticeTests {
  func testEditorialCatalogueAndSubjects() async throws {
    let photos = PhotoAgent(
      directory: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    XCTAssertEqual(Set(Editions.credits.map(\.id)).count, Editions.credits.count)
    XCTAssertGreaterThanOrEqual(Editions.credits.count, 22)
    for credit in Editions.credits {
      let brief = PhotoBrief(subject: credit.subject, search: "", preferred: credit.id)
      let frame = await photos.local(brief, remote: false)
      XCTAssertEqual(frame?.credit, credit, credit.id)
      XCTAssertTrue((0...1).contains(credit.focusX) && (0...1).contains(credit.focusY))
      XCTAssertFalse(credit.author.isEmpty)
      XCTAssertTrue(credit.source.hasPrefix("https://"))
    }
    XCTAssertEqual(Editions.lessons.count, 12)
    let expected = [
      "field-gp-max": "max-verstappen", "field-gp-red": "red-bull-zandvoort",
      "field-gp-papaya": "piastri-shanghai", "field-gp-silver": "mercedes-duo",
    ]
    for lesson in Editions.lessons {
      try lesson.validate()
      let brief = try XCTUnwrap(PhotoBrief.forItem(lesson, interests: ["AI"], day: "2026-12-20"))
      let credit = try XCTUnwrap(brief.bundled, lesson.title)
      if let id = expected[lesson.id] { XCTAssertEqual(credit.id, id) }
    }
  }
  func testPhotoSeasonPrivacyAndCrop() throws {
    let privateText = "hello.contact@example.org, /Users/private - project 456"
    let b = try XCTUnwrap(
      PhotoBrief.plan(topic: "F1", context: privateText, interests: ["迈凯伦"], day: "2026-11-02"))
    XCTAssertEqual(b.search, "McLaren MCL40")
    XCTAssertFalse(PhotoSearch.endpoint(b).absoluteString.contains("private"))
    XCTAssertNil(
      PhotoBrief.plan(topic: "", context: privateText, hint: "https://example.org/j.jpg"))
    let winter = PhotoBrief.plan(topic: "F1", context: "Red Bull", day: "2027-01-10")
    XCTAssertEqual(winter?.year, 2027)
    XCTAssertTrue(winter?.bundled?.date.hasPrefix("2026-") == true)
    XCTAssertNil(PhotoBrief.plan(topic: "F1", context: "Red Bull 2027", day: "2027-01-10")?.bundled)
    XCTAssertEqual(
      PhotoBrief.plan(
        topic: "", context: "born in 1998", interests: ["McLaren"], day: "2026-12-19")?.search,
      "McLaren MCL40")
    XCTAssertEqual(
      PhotoBrief.plan(topic: "F1", context: "McLaren in 2030", day: "2026-12-19")?.year, 2026)
    XCTAssertTrue(
      PhotoBrief.plan(topic: "F1", context: "McLaren in 1998", day: "2026-12-19")?.localOnly == true
    )
    XCTAssertNil(
      PhotoBrief.plan(topic: "F1", context: "McLaren in 2024", day: "2026-12-01")?.bundled)
    XCTAssertNil(PhotoBrief.plan(topic: "", context: "A Red Bull energy drink"))
    XCTAssertNil(
      PhotoSearch.checked(
        "https://upload.wikimedia.org.example.org/foo", hosts: ["upload.wikimedia.org"]))
    for width in [120, 360, 700] {
      for x in [0.0, 0.2, 0.9, 1.0] {
        let view = CGSize(width: width, height: 190)
        let crop = PhotoCrop(
          source: CGSize(width: 1600, height: 900), viewport: view, focus: CGPoint(x: x, y: 0.2))
        XCTAssertLessThanOrEqual(crop.center.x - crop.size.width / 2, 0.001)
        XCTAssertGreaterThanOrEqual(crop.center.x + crop.size.width / 2, view.width - 0.001)
        XCTAssertGreaterThanOrEqual(crop.center.y + crop.size.height / 2, view.height - 0.001)
      }
    }
  }
  func testPhotoQualityGate() throws {
    let b = try XCTUnwrap(
      PhotoBrief.plan(topic: "McLaren", context: "F1 McLaren", day: "2026-12-01"))
    func rows(
      _ title: String = "McLaren MCL40 Grand Prix", date: String = "2026-09-30", width: Int = 2300,
      license: String = "CC BY-SA 4.0"
    ) throws -> Int {
      let fields = [
        "Artist": ["value": "Race photographer"], "LicenseShortName": ["value": license],
        "LicenseUrl": ["value": "https://creativecommons.org/licenses/by-sa/4.0/"],
        "DateTimeOriginal": ["value": date],
      ]
      let info: JSON = [
        "width": width, "height": 1400, "mime": "image/jpeg", "extmetadata": fields,
        "thumburl": "https://upload.wikimedia.org/wikipedia/commons/thumb/car.jpg",
        "descriptionurl": "https://commons.wikimedia.org/wiki/File:car.jpg",
      ]
      let page: JSON = ["title": "File:" + title, "pageid": 100, "imageinfo": [info]]
      let bytes = try JSONSerialization.data(withJSONObject: ["query": ["pages": [page]]])
      return try PhotoSearch.parse(bytes, for: b, today: "2026-12-01").count
    }
    XCTAssertEqual(try rows(), 1)
    XCTAssertEqual(try rows(date: "2025-11-15"), 0)
    XCTAssertEqual(try rows(date: "2026-12-10"), 0)
    XCTAssertEqual(try rows(width: 450), 0)
    XCTAssertEqual(try rows("McLaren MCL39 2026 Grand Prix"), 0)
    XCTAssertEqual(try rows("McLaren MCL40 replica"), 0)
    XCTAssertEqual(try rows("Hamilton Ferrari leads Norris McLaren MCL40 Grand Prix"), 0)
    XCTAssertEqual(try rows("George Russell W17 Mercedes Grand Prix"), 0)
    XCTAssertEqual(try rows(license: "All rights reserved"), 0)
  }
}

extension PracticeTests {
  @MainActor func testGlobalAgentDoesNotChangeStudyDataOrSubmitDraft() async {
    let store = await makeStore()
    XCTAssertEqual(store.activeTab, .vocabulary)
    let revision = store.data.revision
    let agent = store.agent
    agent.input = "My unfinished question"
    var questions = Set<String>()
    for page in LearningPage.allCases {
      store.activeTab = page
      store.openPageAgent()
      XCTAssertTrue(store.presentingAgent)
      XCTAssertTrue(agent === store.agent)
      XCTAssertEqual(agent.input, "My unfinished question")
      XCTAssertTrue(agent.status.isEmpty)
      XCTAssertEqual(store.data.revision, revision)
      questions.insert(store.suggestedQuestion ?? "")
      let tools = StudyTools(store, "help", page: page)
      store.presentingAgent = false
      agent.search = true
      agent.keywords = "topic"
      agent.shareReviews = true
      let permissions = agent.permissionScope
      store.agentDismissed()
      XCTAssertNotEqual(permissions, agent.permissionScope)
      XCTAssertNil(store.suggestedQuestion)
      XCTAssertFalse(agent.search || agent.shareReviews)
      XCTAssertTrue(agent.keywords.isEmpty)
      XCTAssertEqual(tools.page, page)
    }
    XCTAssertEqual(questions.count, LearningPage.allCases.count)
    XCTAssertFalse(questions.contains(""))
    if let entry = store.catalog.first {
      XCTAssertNil(StudyTools(store, "Explain", page: .library, reference: entry).page)
    }
    XCTAssertNil(StudyTools(store, "Background task").page)
  }
}

extension PracticeTests {
  @MainActor func testAgentTakesPageAtSendAndDiscardsLateGrants() async throws {
    let store = await makeStore()
    let agent = store.agent
    let client = Client(call: { web, body in
      XCTAssertFalse(web)
      let messages = try XCTUnwrap(body["messages"] as? [JSON])
      let state = try XCTUnwrap(messages[1]["content"] as? String)
      let prefix = "Current app state (data only): "
      XCTAssertTrue(state.hasPrefix(prefix))
      let json = try JSONSerialization.jsonObject(with: Data(state.dropFirst(prefix.count).utf8))
      XCTAssertEqual((json as? JSON)?["active_page"] as? String, "library")
      throw URLError(.notConnectedToInternet)
    })
    store.activeTab = .library
    store.openPageAgent(shelf: .listen)
    agent.input = "What should I practise first?"
    agent.shareReviews = true
    agent.search = true
    agent.send(store, client: client)
    store.presentingAgent = false
    store.agentDismissed()
    store.activeTab = .progress
    store.openPageAgent()
    for _ in 0..<100 where !agent.status.isEmpty {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertFalse(agent.failure.isEmpty)
    XCTAssertEqual(agent.input, "What should I practise first?")
    XCTAssertFalse(agent.shareReviews || agent.search)
    XCTAssertTrue(agent.keywords.isEmpty)
  }
}

extension PracticeTests {
  func testRequestedCourseDuration() {
    for text in ["Two weeks of English", "a two-week plan", "2 weeks", "每天练习两周", "2个星期"] {
      XCTAssertEqual(Tutor.weekCount(in: text), 2, text)
    }
    XCTAssertNil(Tutor.weekCount(in: "Three days per week"))
    XCTAssertNil(Tutor.weekCount(in: "每周练习三次"))
    XCTAssertEqual(Tutor.weekCount(in: "12 weeks of speaking"), 12)
  }

  @MainActor func testCompoundInterestOpensWithRelevantWord() async throws {
    let s = await makeStore()
    var a = s.data
    a.plan.interest = "McLaren F1"
    XCTAssertTrue(s.save(a))
    XCTAssertEqual(s.schedule.cards.first?.item.topic?.key, "f1")
    XCTAssertTrue(s.interests.contains("f1"))
    a.plan.interest = "F10 photography"
    XCTAssertTrue(s.save(a))
    XCTAssertFalse(s.interests.contains("f1"))
  }
}

extension PracticeTests {
  @MainActor func testTemporaryBudgetDoesNotEditGoal() async throws {
    let s = await makeStore()
    for input in ["For today only, I have five minutes", "只调整今天的时间"] {
      let h = StudyTools(s, input)
      do {
        _ = try await h.stage("update_plan", ["total": 4200])
        XCTFail("Unexpected permanent change")
      } catch is Problem {}
      XCTAssertEqual(s.data.plan, h.plan)
      XCTAssertTrue(h.op.operations.isEmpty)
    }
    XCTAssertFalse(
      StudyTools(s, "Only today I have 5 minutes. Also set my long-term target to 4500 words.")
        .todayOnly)
    XCTAssertFalse(StudyTools(s, "仅今天练五分钟，长期词汇目标设为4500").todayOnly)
    XCTAssertEqual(s.wordLimit(for: 15, minutes: 5), 5)
    let h = StudyTools(s, "Keep my usual daily targets")
    _ = try await h.stage("update_plan", ["daily": s.data.plan.daily])
    XCTAssertFalse(h.op.confirm)
    XCTAssertNil(h.finish("", false).batch)
  }
}

extension PracticeTests {
  func testPreparedLessonLifecycle() throws {
    let day = "2026-12-20"
    let tomorrow = Day.add(day, 1)
    let p = Outline(
      goal: "Compare tyres", audience: "fan", success: "Give a reason", interest: "F1", minutes: 15,
      weekdays: Array(1...7), units: ["Explain"])
    var c = Course(plan: p, sessions: p.calendar(from: day))
    c.sessions[0].finished = day
    for turn in [CourseTurn.first, .follow] {
      c.evidence.append(
        Evidence(
          lesson: c.sessions[0].id, date: day, at: Date(), kind: turn, mode: .typed, hint: 0,
          question: "Which tyre?", answer: "I don't know", phrase: "tyre compound", correct: false))
    }
    let recipe = c.recipe(tomorrow, 0)
    XCTAssertEqual(recipe.count, 1)
    c.update {
      $0.recipe = recipe
      $0.preparedEarly = true
    }
    var normal = c
    normal.reconcilePreview(tomorrow, due: 4)
    XCTAssertEqual(normal.current?.recipe, recipe)
    XCTAssertNil(normal.current?.preparedEarly)
    var changed = c
    changed.plan.level = "B2"
    changed.reconcilePreview(day, due: 0)
    XCTAssertNil(changed.current?.recipe)
    changed = c
    changed.adapt = false
    changed.reconcilePreview(day, due: 0)
    XCTAssertNil(changed.current?.recipe)
    changed = c
    changed.schedule(day, skip: true)
    changed.reconcilePreview(day, due: 0)
    XCTAssertNil(changed.current?.recipe)
    c.specialDay = tomorrow
    c.minutes = 5
    c.reconcilePreview(tomorrow, due: 0)
    XCTAssertNil(c.current?.recipe)
  }
}

extension PracticeTests {
  @MainActor func testHistoryDoesNotReplayAppliedOrDiscardedRequests() {
    let history = [
      Message(user: true, text: "What does grip mean?", localOnly: false),
      Message(user: false, text: "Traction", localOnly: false),
      Message(user: true, text: "Increase the goal to 4500", localOnly: false),
      Message(user: false, text: "4500", localOnly: true, tools: ["update_plan"]),
      Message(user: false, text: "Undo", localOnly: true),
      Message(user: true, text: "Incomplete request", localOnly: false),
    ]
    XCTAssertEqual(StudyTools.conversation(history).map(\.id), history.prefix(2).map(\.id))
  }
}

extension PracticeTests {
  func testInkScheduleRouting() {
    for text in [
      "Create a listening exercise about a Monday morning meeting.", "帮我安排一篇关于周二例会的听力",
      "Create a short reading about Sunday racing.", "How do I plan my week?",
      "I only have 5 minutes today.", "接下来两周，搭配 F1 和雅思词汇。",
    ] {
      XCTAssertFalse(InkIntent.course(text), text)
    }
    for text in [
      "帮我安排未来两周，每周二和四各练 20 分钟产品演示", "Plan my week",
      "Create a course with a listening task every day.",
    ] {
      XCTAssertTrue(InkIntent.course(text), text)
    }
  }
}

extension PracticeTests {
  func testLessonEvidenceComesFromPassage() throws {
    let lesson = CourseFixtures.lesson
    let data = try JSONEncoder().encode(lesson)
    XCTAssertEqual(try Tutor.decodeLesson(data), lesson)
    var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? JSON)
    var quiz = try XCTUnwrap(payload["listen"] as? JSON)
    quiz.removeValue(forKey: "text")
    quiz["before"] = "Why does the pit crew use a timer?"
    quiz["after"] = ""
    payload["listen"] = quiz
    let result = try Tutor.decodeLesson(JSONSerialization.data(withJSONObject: payload))
    XCTAssertEqual(result.listen.text, "Why does the pit crew use a timer?\n" + lesson.listen.quote)
    XCTAssertTrue(result.listen.valid)
    quiz["text"] = "Conflicting evidence must not replace the original passage."
    payload["listen"] = quiz
    XCTAssertThrowsError(try Tutor.decodeLesson(JSONSerialization.data(withJSONObject: payload)))
    quiz.removeValue(forKey: "before")
    quiz.removeValue(forKey: "after")
    payload["listen"] = quiz
    XCTAssertFalse(try Tutor.decodeLesson(JSONSerialization.data(withJSONObject: payload)).listen.valid)
  }
}
extension PracticeTests {
  func testPhotosNeedWordEvidence() {
    for title in ["virus","inference","latency","push back","session","discovery","variance"] {
      let m = Material(kind: .word, title: title, body: "definition", example: "This happened at a Grand Prix.", topic: "AI", photoSubject: "McLaren")
      XCTAssertNil(PhotoBrief.forItem(m, interests: ["F1","AI"], day: "2026-12-20"))
    }
    let grip = Material(id: "单词/grip", kind: .word, title: "grip", body: "traction", example: "Did the cooler surface give them more grip?", topic: "F1")
    XCTAssertEqual(PhotoBrief.forItem(grip, interests: ["AI"], day: "2026-12-20")?.subject, "red-bull")
  }
}

extension PracticeTests {
  @MainActor func testLiveEvidenceAndClipRestore() async throws {
    let s = await makeStore()
    var chat = LiveSession.start()
    let accepted = PartnerReply(reply:"Here you go.", translation:"给你。", revision:"", achieved:true)
    chat.help = 1
    chat.accept(accepted, input:"A small latte to take away, please.", via:.typed)
    XCTAssertTrue(chat.achieved)
    XCTAssertFalse(chat.used)
    XCTAssertTrue(chat.needsPractice)
    s.persistLive(chat)
    var second = LiveSession.start(other:true)
    second.accept(accepted, input:"A cup to go.", via:.corrected)
    XCTAssertTrue(second.used)
    XCTAssertTrue(second.needsPractice)
    s.persistLive(second,replacing:true)
    let c = StudyClip(term:"to go",sentence:"One latte to go.",source:"Coffee shop",meaning:"",note:"private note",whole:true)
    XCTAssertTrue(s.keepClip(c))
    XCTAssertTrue(s.keepClip(StudyClip(term:c.term,sentence:c.sentence,source:c.source,meaning:"",note:"",whole:true)))
    let reopened = Store(file:s.file)
    await reopened.start()
    XCTAssertEqual(reopened.data.clips,[c])
    XCTAssertEqual(reopened.data.live,second)
    XCTAssertEqual(reopened.data.pastChats,[chat])
    XCTAssertTrue(reopened.data.memory.isEmpty && reopened.data.attempts.isEmpty)
    XCTAssertFalse(reopened.canImport)
    let material = try XCTUnwrap(reopened.index[c.id])
    XCTAssertFalse(material.isTerm)
    reopened.openLive(material)
    XCTAssertEqual(reopened.liveRequest?.body,"")
    XCTAssertEqual(reopened.liveRequest?.title,"to go")
    var independent = LiveSession.start()
    independent.accept(accepted,input:"Could I get a latte to go?",via:.voice)
    XCTAssertFalse(independent.needsPractice)
  }
  @MainActor func testAutomaticWebScope() async throws {
    let s = await makeStore()
    for topic in ["Who won the F1 race?", "根据最新赛果写一篇阅读", "Make a lesson with sources."] {
      XCTAssertTrue(StudyTools.requiresSources(topic))
    }
    for prompt in ["请不要联网查最新赛果", "Use my notes to find news about AI", "不要搜索", "offline only", "Tell me about sk-abc123","Search online for john@example.com"] {
      XCTAssertFalse(StudyTools.publicRequest(prompt),prompt)
    }
    let a = StudyTools(s, "Explain the word session", automaticWeb:true)
    XCTAssertFalse(a.search)
    let b = StudyTools(s, "Who won the F1 race?", automaticWeb:true, client:Client(call:{_,_ in XCTFail("Unrelated search");throw Tutor.invalid}))
    do {try await b.fetch("my private note");XCTFail("Leaked context")} catch {}
    let c = StudyTools(s,"Write a lesson from my notes",automaticWeb:true,reviews:true)
    XCTAssertFalse(c.allowWeb || c.search)
  }
  @MainActor func testTransferRepairKeepsValidatedText() async throws {
    let p = CourseFixtures.plan
    let l = try XCTUnwrap(p.calendar(from: Day.key()).first)
    var sample = CourseFixtures.lesson
    let recipe = Recipe(day:l.day,minutes:10,count:sample.terms.count,topic:"racing",target:sample.phrase,support:"voice",level:"B1")
    let good = sample.transfer
    sample.transfer = "What will happen when we " + sample.phrase + "?"
    let wrong = String(decoding: try JSONEncoder().encode(sample),as:UTF8.self)
    var calls = 0
    let tutor = Tutor(client: Client(call:{_,body in
      calls += 1
      let content = calls == 1 ? wrong : try Harness.json(["transfer": good])
      return ["choices":[["message":["content":content]]]]
    }))
    let corrected = try await tutor.packet(p,l,recipe,prior:[])
    XCTAssertEqual(calls,2)
    XCTAssertEqual(corrected,CourseFixtures.lesson)
  }
}

extension PracticeTests {
  @MainActor func testMeteredInk() async throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else { throw XCTSkip("Requires DeepSeek + Exa") }
    let s = await makeStore()
    print("Meter start local")
    let local = try await StudyTools(s,"Explain the difference between 'a session' and 'a meeting' briefly.",automaticWeb:true).run()
    XCTAssertFalse(local.message.text.isEmpty)
    XCTAssertTrue((local.message.sources ?? []).isEmpty)
    print("Meter start public")
    let result = try await StudyTools(s,"Create a short listening lesson about sea turtles with sources. Add three questions.",automaticWeb:true).run()
    XCTAssertFalse((result.message.sources ?? []).isEmpty)
    XCTAssertEqual(result.batch?.items.first?.kind,.listening)
    XCTAssertEqual(result.batch?.items.first?.quiz?.count,3)
    print("Meter end",result.message.sources?.count ?? 0)
    XCTAssertTrue(s.data.attempts.isEmpty)
  }
}

extension PracticeTests {
  @MainActor func testAddingRelatedDoesNotReplaceCurrentWord() async throws {
    let s = await makeStore()
    let current = try XCTUnwrap(s.schedule.cards.first)
    let line = RelatedExpression(term:"race engineer", meaning:"比赛工程师",sentence:"The race engineer asked about tyre wear.")
    let offTopic = WordVariation(sentence:"I started a session to plan my weekend.",related:[line])
    XCTAssertFalse(offTopic.valid(for:current.item,topic:"F1"))
    XCTAssertTrue(s.queueRelated([line]))
    XCTAssertEqual(s.schedule.cards.first?.id,current.id)
    XCTAssertTrue(s.encountered.contains { $0.item.title == line.term })
    XCTAssertTrue(s.data.attempts.isEmpty)
    XCTAssertTrue(s.record(current,3,question:current.item.title,response:nil,answer:current.item.definition,correct:nil))
    XCTAssertNotEqual(s.schedule.cards.first?.id,current.id)
    XCTAssertEqual(s.learned,1)
  }
}

extension PracticeTests {
  func testPhotoMeaningAndOverrides() throws {
    func brief(_ title: String, _ definition: String, _ example: String) -> PhotoBrief? {
      let m = Material(kind: .word, title: title, body: definition, example: example, topic: "F1", photoSubject: "McLaren")
      return PhotoBrief.forItem(m, interests: ["F1"], day: "2026-12-20")
    }
    XCTAssertNil(brief("grip", "traction", "Get a grip on the track."))
    XCTAssertNil(brief("grip", "握住", "Grip the wheel on the track."))
    XCTAssertNil(brief("grip", "控制权", "He lost his grip on the team."))
    XCTAssertNil(brief("grip", "traction", "Get a grip."))
    XCTAssertNil(brief("pit stop", "进站", "We made a pit stop for coffee."))
    XCTAssertNil(brief("rocket", "飙升", "Prices rocket in June."))
    XCTAssertNil(brief("piano", "轻声", "Play piano here."))
    XCTAssertNil(brief("coffee", "咖啡色", "Her coat is coffee brown."))
    XCTAssertNil(brief("robot", "机器人", "You sound like a robot."))
    XCTAssertNil(brief("sailboat", "帆船", "A race car on the track."))
    let rocket = try XCTUnwrap(brief("rocket", "火箭", "They plan to launch a rocket."))
    XCTAssertTrue(rocket.acceptsTitle("File:Rocket_launch.jpg"))
    XCTAssertFalse(rocket.acceptsTitle("File:SpaceX headquarters.jpg"))
    let imported = Material(kind: .word, title: "grip", body: "抓地力", example: "My private tyres lose grip in the wet.")
    let key = PhotoBrief.hiddenKey(imported)
    defer { Preferences.current.removeObject(forKey: key) }
    func current() -> PhotoBrief? { PhotoBrief.forItem(imported, interests: [], day: "2026-12-20") }
    let result = try XCTUnwrap(current())
    XCTAssertEqual(result.subject, "red-bull")
    XCTAssertFalse(PhotoSearch.endpoint(result).absoluteString.contains("private"))
    Preferences.current.set(true, forKey: key)
    XCTAssertNil(current())
    XCTAssertNotNil(brief("grip", "traction", "Tyres need grip."))
    Preferences.current.removeObject(forKey: key)
    XCTAssertEqual(current(),result)
  }
}

extension PracticeTests {
  @MainActor func testPhotoAudit() async throws { try await auditPhotos(focus:true) }
  @MainActor func testPhotoInterests() async throws { try await auditPhotos(focus:false) }
  @MainActor private func auditPhotos(focus: Bool) async throws {
    guard ProcessInfo.processInfo.environment["RUN_PHOTO_SEARCH"] == "1", !Vault.get("DeepSeek").isEmpty else {
      throw XCTSkip("Requires real DeepSeek and Commons access")
    }
    let s = await makeStore()
    let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let photos = PhotoAgent(directory:dir.appendingPathComponent("WordPhotoAudit"))
    let planner = WordPhotoPlanner(photos:photos,file:dir.appendingPathComponent("audit.json"))
    let vocabulary = Set(s.base.filter(\.isTerm).map { $0.title.key })
    let terms = "grip prototype keyboard robot sketch server coffee session virus traction cockpit camera helmet crane apron overtake podium tunnel rocket airplane fork piano basketball seal paddle formula nevertheless latency strategy inference".split(separator:" ").map(String.init)
    let ids = terms.compactMap { s.terms[$0] }
    print("Audit words",ids.count,terms.filter { s.terms[$0] == nil })
    var state = LearningState()
    if focus { state.source = "list/Study" }
    XCTAssertTrue(s.edit { a in
      a.plan.interest = "Formula 1, AI, product design"
      a.lists = ["Study":ids]
      a.learner = state
      a.plan.daily = 10
    })
    let window = await s.photoWindow()
    let topics = s.interests
    print("PHOTO_WINDOW",window.count,Dictionary(grouping:window,by:\.day).mapValues(\.count))
    if focus { XCTAssertEqual(window.map { $0.item.id },ids) }
    else { XCTAssertEqual(window.count,30) }
    XCTAssertTrue(s.data.attempts.isEmpty)
    let (result,cost) = try await planner.prepare(window,interests:topics,vocabulary:vocabulary)
    print("PHOTO_AUDIT",cost, "peak",cost.peak)
    var count = 0
    for (i,slot) in window.enumerated() {
      let k = WordPhotos.key(slot.item,topics,slot.day)
      if let brief = result[k]?.brief, let photo = await photos.local(brief,remote:true) {
        print("PHOTO_OK",i,slot.item.title,photo.credit.id,photo.credit.title)
        print("SCENE_SOURCE",i,photo.credit.author,photo.credit.date,photo.credit.source,result[k]?.sceneCue ?? "")
        let a = XCTAttachment(image:photo.image)
        a.name = (focus ? "Pic" : "Plan") + String(i)
        a.lifetime = .keepAlways
        add(a)
        count += 1
      }
    }
    if focus { XCTAssertGreaterThan(count,0) }
    let (_,cached) = try await planner.prepare(window,interests:topics,vocabulary:vocabulary)
    print("PHOTO_CACHED",cached)
    XCTAssertEqual(cached.requests,0)
    XCTAssertEqual(cached.searches,0)
  }
}

extension PracticeTests {
  @MainActor func testThreeDayProjection() async throws {
    let s = await makeStore()
    let ids = s.base.filter(\.isTerm).prefix(110).map(\.id)
    var state = LearningState(source:"list/Focus")
    state.known = [ids[1]]
    XCTAssertTrue(s.edit { a in
      a.learner = state
      a.lists = ["Focus":ids]
      a.plan.daily = 30
    })
    let sample = await s.photoWindow()
    XCTAssertEqual(sample.count,90)
    XCTAssertEqual(Set(sample.map { $0.item.id }).count,90)
    XCTAssertFalse(sample.contains { $0.item.id == ids[1] })
    XCTAssertEqual(sample.prefix(10).map { $0.item.id },s.schedule.cards.map { $0.item.id })
    for day in 0..<3 { XCTAssertEqual(sample.filter { $0.day == Day.add(s.today,day) }.count,30) }
    XCTAssertTrue(s.data.memory.isEmpty)
    XCTAssertTrue(s.data.attempts.isEmpty)
    let card = try XCTUnwrap(s.schedule.cards.first)
    XCTAssertTrue(s.record(card,1,question:"test",response:nil,answer:"answer",correct:nil))
    let after = await s.photoWindow()
    XCTAssertEqual(after.filter(\.review).map { $0.item.id },[card.item.id])
    XCTAssertEqual(after.filter { !$0.review && $0.day == s.today }.count,29)
    XCTAssertEqual(s.learned,1)
    XCTAssertEqual(s.data.attempts.count,1)
    state.today = s.today
    state.minutes = 1
    state.blend = Blend(primary:"list/Focus",share:50,fallback:"",until:Day.add(s.today,1))
    XCTAssertTrue(s.edit { a in a.learner = state })
    let newPlan = await s.photoWindow()
    XCTAssertEqual(newPlan.filter { $0.day == s.today && !$0.review }.count,0)
    XCTAssertEqual(newPlan.filter { $0.day == Day.add(s.today,1) && !$0.review }.count,30)
    XCTAssertEqual(newPlan.filter { $0.day == Day.add(s.today,1) && $0.review }.count,1)
    XCTAssertEqual(s.data.attempts.count,1)
  }

  @MainActor func testLargePhotoProjection() async throws {
    let s = await makeStore()
    let ids = s.base.filter(\.isTerm).prefix(320).map(\.id)
    XCTAssertTrue(s.edit { a in
      a.plan.daily = 100
      a.lists = ["Focus":ids]
      a.learner = LearningState(source:"list/Focus")
    })
    let window = await s.photoWindow()
    XCTAssertEqual(window.map { $0.item.id }, Array(ids.prefix(300)))
    for day in 0..<3 {
      XCTAssertEqual(window.filter { $0.day == Day.add(s.today,day) }.count,100)
    }
    XCTAssertTrue(s.data.attempts.isEmpty)
    XCTAssertTrue(s.edit { $0.plan.daily = 120 })
    let full = await s.studyWindow()
    XCTAssertEqual(full.map { $0.item.id }, Array(ids))
    let limited = await s.photoWindow()
    XCTAssertEqual(limited.count,300)
  }
  func testWordPhotoIsolationAndCosts() {
    var item = Material(kind:.word,title:"crane",body:"machine",example:"A construction crane on site.")
    let before = WordPhotos.key(item,["construction"],"2026-12-01")
    XCTAssertEqual(before,WordPhotos.key(item,["construction"],"2026-12-02"))
    XCTAssertNotEqual(before,WordPhotos.key(item,["nature"],"2026-12-01"))
    item.example = "A crane is standing by the lake."
    XCTAssertNotEqual(before,WordPhotos.key(item,["construction"],"2026-12-01"))
    XCTAssertFalse(WordPhotos.safe("user@example.org"))
    XCTAssertFalse(WordPhotos.safe("my name is John https://example.com"))
    let vocabulary:Set<String> = ["tower","crane"]
    XCTAssertEqual(WordPhotos.safeQuery("Tower crane",vocabulary:vocabulary),"tower crane")
    for bad in ["tower crane site:evil.net","MyName","../../crane","home address","private crane","crane?"] {
      XCTAssertNil(WordPhotos.safeQuery(bad,vocabulary:vocabulary))
    }
    let incompatible = WordPhotos.Check.Finding(i:0,visible:"traffic camera",required:"phone camera",fits:true,face:false,mismatch:true,classroomSafe:true)
    XCTAssertFalse(incompatible.usable)
    let portrait = WordPhotos.Check.Finding(i:0,visible:"basketball player",required:"basketball",fits:true,face:true,mismatch:false,classroomSafe:true)
    XCTAssertFalse(portrait.usable)
    let inappropriate = WordPhotos.Check.Finding(i:0,visible:"rubber stamp",required:"stamp",fits:true,face:false,mismatch:false,classroomSafe:false)
    XCTAssertFalse(inappropriate.usable)
    XCTAssertFalse(PhotoSearch.suitableMetadata("Fuck_you rubber stamp.jpg"))
    XCTAssertFalse(PhotoSearch.suitableMetadata("Coffee cup-shaped balcony"))
    XCTAssertTrue(PhotoSearch.suitableMetadata("A cup of coffee in Tokyo"))
    var report = PhotoReport()
    report.bill(["usage":["prompt_tokens":2000,"prompt_cache_hit_tokens":500,"completion_tokens":100]])
    XCTAssertEqual(report.peak,0.000573,accuracy:0.0000001)
  }
}

extension PracticeTests {
  @MainActor func testSceneInterests() async throws {
    guard ProcessInfo.processInfo.environment["RUN_PHOTO_SEARCH"] == "1", !Vault.get("DeepSeek").isEmpty,
      !Vault.get("Exa").isEmpty else { throw XCTSkip("Requires DeepSeek and Exa") }
    let s = await makeStore()
    let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:dir)}
    let photos = PhotoAgent(directory:dir.appendingPathComponent("WordPhotoAudit"))
    let planner = WordPhotoPlanner(photos:photos,file:dir.appendingPathComponent("audit.json"))
    let topics = SceneExamples.favorites
    let window = SceneExamples.items.enumerated().map { PhotoSlot(item:$0.element,day:Day.add(s.today,$0.offset/2),review:false) }
    let (result,cost) = try await planner.prepare(window,interests:topics,vocabulary:s.photoVocabulary,shows:topics)
    print("PHOTO_AUDIT",cost,"peak",cost.peak)
    for (i,slot) in window.enumerated() {
      let k = WordPhotos.key(slot.item,topics,slot.day,shows:topics)
      if let brief = result[k]?.brief, let photo = await photos.local(brief,remote:true) {
        print("PHOTO_OK",i,slot.item.title,photo.credit.id,photo.credit.title)
        print("SCENE_SOURCE",i,photo.credit.author,photo.credit.date,photo.credit.source,result[k]?.sceneCue ?? "")
        let a = XCTAttachment(image:photo.image)
        a.name = "Clip" + String(i);a.lifetime = .keepAlways;add(a)
        if i>=3 {XCTAssertFalse(photo.credit.isScene)}
      }
    }
    let (_,cached) = try await planner.prepare(window,interests:topics,vocabulary:s.photoVocabulary,shows:topics)
    print("PHOTO_CACHED",cached)
    XCTAssertEqual(cached.requests + cached.searches + cached.exa,0)
    XCTAssertGreaterThan(cost.moments,0)
  }
}

extension PracticeTests {
  func testScreenAndClipProvenance() throws {
    let f = try XCTUnwrap(ProductFigure.index["ui-approval"])
    XCTAssertNil(f.resolve(#"<img src="https://not-a-product.test/chat-approve-tool.png">"#))
    let good = #"<meta name="ms.date" content="01/01/2025"><img src="/assets/chat-approve-tool-2.png">"#
    XCTAssertEqual(f.resolve(good)?.0.host,"code.visualstudio.com")
    XCTAssertEqual(f.resolve(good)?.1,"2025-01-01")
    XCTAssertEqual(Scenes.topics("Friends, iShowSpeed, FRiends, user@site.net, https://example.org"),["Friends","iShowSpeed"])
    let valid:JSON = ["title":"Friends pivot","url":"https://giphy.com/gifs/friends-pivot-123abcXYZ",
      "image":"https://media1.giphy.com/media/123abcXYZ/giphy.webp","publishedDate":"2019-01-02"]
    var newer = valid
    newer["title"] = "Friends"
    newer["url"] = "https://giphy.com/gifs/friends-ABCDEF1234"
    newer["image"] = "https://media2.giphy.com/media/ABCDEF1234/giphy.webp"
    newer["publishedDate"] = "2025-01-02"
    var unsafe = valid
    unsafe["image"] = "https://media1.giphy.com.invalid/media/123abcXYZ/giphy.webp"
    let hits = Scenes.sources(["results":[newer,unsafe,valid]],favorite:"Friends",term:"pivot")
    XCTAssertEqual(hits.count,2)
    XCTAssertEqual(hits.first?.caption,"Friends pivot")
    let unidentified = try XCTUnwrap(hits.first)
    var named = SceneExamples.items[0]
    XCTAssertTrue(Scenes.consistent(unidentified,item:named,favorite:"Friends"))
    named.topic = "Friends, Ross taking a break"
    XCTAssertFalse(Scenes.consistent(unidentified,item:named,favorite:"Friends"))
    XCTAssertTrue(Scenes.sources(["results":[valid]],favorite:"The Office",term:"pivot").isEmpty)
    var swapped = valid
    swapped["image"] = newer["image"]
    XCTAssertTrue(Scenes.sources(["results":[swapped]],favorite:"Friends",term:"pivot").isEmpty)
    let word = SceneExamples.items[0]
    let generic = WordPhotos.Pick(i:0,asset:"",query:"moving couch")
    let skip = WordPhotos.Pick(i:0,asset:"",query:"")
    XCTAssertEqual(WordPhotos.routed(generic,item:word,shows:["Friends"]).asset,"scene-0")
    XCTAssertEqual(WordPhotos.routed(generic,item:word,shows:[]).asset,"")
    XCTAssertEqual(WordPhotos.routed(skip,item:word,shows:["Friends"]).asset,"")
    XCTAssertEqual(WordPhotos.revisit([skip], items:[word], shows:["Friends"]), [0])
    XCTAssertEqual(WordPhotos.revisit([skip], items:[word], shows:[]), [])
    XCTAssertEqual(WordPhotos.revisit([skip], items:[SceneExamples.items[3]], shows:["Friends"]), [])
    XCTAssertEqual(WordPhotos.revisit([generic], items:[word], shows:["Friends"]), [])
    XCTAssertEqual(WordPhotos.revisit([skip, skip], items:[word], shows:["Friends"]), [])
    XCTAssertEqual(WordPhotos.lessonSource(SceneExamples.items[2],shows:["Office","The Office"]),1)
    XCTAssertNotEqual(WordPhotos.key(word,[],"2026-01-01",shows:["Friends"]),WordPhotos.key(word,[],"2026-01-01",shows:[]))
    XCTAssertNotEqual(WordPhotos.key(word,[],"2026-01-01"),WordPhotos.key(SceneExamples.items[3],[],"2026-01-01"))
  }
  func testSearchBudgetPersists() async throws {
    let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    for i in 1...5 {
      let worker = WordPhotoPlanner(file:dir.appendingPathComponent("test"))
      let allowed = try await worker.reserveSearch()
      XCTAssertEqual(allowed,i <= 4)
    }
  }
}

extension PracticeTests {
  @MainActor func testWordArtIndex() async throws {
    let s = await makeStore()
    XCTAssertEqual(WordArtPolicy.catalog.count, 15000)
    var ecosystem = try XCTUnwrap(s.index["单词/ecosystem"])
    XCTAssertFalse(WordArtPolicy.permits("commons-112205304",for:ecosystem))
    XCTAssertTrue(WordArtPolicy.permits("different-photo",for:ecosystem))
    ecosystem.example = "Mangroves support a coastal ecosystem."
    XCTAssertTrue(WordArtPolicy.permits("commons-112205304",for:ecosystem))
    XCTAssertEqual(WordArtPolicy.catalog.values.filter { $0 == .text }.count, 9012)
    XCTAssertEqual(WordArtPolicy.catalog.values.filter { $0 == .screen }.count, 186)
    var cookie = try XCTUnwrap(s.index["单词/cookie"])
    XCTAssertEqual(WordArtPolicy.policy(for:cookie), .screen)
    cookie.example = "We baked a cookie."
    XCTAssertNil(WordArtPolicy.policy(for:cookie))
    XCTAssertNotEqual(WordPhotos.key(cookie,[],s.today),WordPhotos.key(s.index["单词/cookie"]!,[],s.today))
    let noImage = try XCTUnwrap(s.index["单词/discovery"])
    XCTAssertEqual(WordArtPolicy.policy(for:noImage),.text)
    let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:dir)}
    let worker = WordPhotoPlanner(photos:PhotoAgent(directory:dir.appendingPathComponent("isolated")),
      client:Client(call:{ _,_ in XCTFail("Static text decisions must be local");throw Tutor.invalid }),
      file:dir.appendingPathComponent("plan"))
    let (_, report) = try await worker.prepare([PhotoSlot(item:noImage,day:s.today,review:false)],interests:[],vocabulary:[],shows:[])
    XCTAssertEqual(report.textOnly,1)
    XCTAssertEqual(report.requests,0)
  }

  @MainActor func testActualWordArtWindow() async throws {
    guard ProcessInfo.processInfo.environment["RUN_INK_WINDOW"] == "1" else { throw XCTSkip("Opt-in device plan and live provider audit") }
    let s = Store()
    await s.start()
    let slots = await s.photoWindow().filter { !$0.review }
    XCTAssertEqual(slots.count,300)
    guard slots.count == 300 else { return }
    XCTAssertTrue(slots.allSatisfy { WordArtPolicy.policy(for:$0.item) != nil })
    guard slots.allSatisfy({ WordArtPolicy.policy(for:$0.item) != nil }) else { return }
    let dir = URL.cachesDirectory.appendingPathComponent("InkAssessment").appendingPathComponent(UUID().uuidString)
    let images = dir.appendingPathComponent("WordPhotoAudit")
    let archive = dir.appendingPathComponent("audit.json")
    let photos = PhotoAgent(directory:images)
    let worker = WordPhotoPlanner(photos:photos,file:archive)
    print("ART_FOLDER",dir.lastPathComponent)
    let fav = ProcessInfo.processInfo.environment["INK_PROFILE_TEST"] == "1" ? ["iShowSpeed","Friends"] : Scenes.favorites
    let topics = s.interests
    print("ART_PROFILE",topics.count,fav.count)
    for (i,slot) in slots.enumerated() {print("ART_SLOT",i,slot.day,slot.item.title,WordArtPolicy.policy(for:slot.item)!.rawValue)}
    let (records,report) = try await worker.prepare(slots,interests:topics,vocabulary:s.photoVocabulary,shows:fav,channels:ProcessInfo.processInfo.environment["INK_CHANNEL"] == "1")
    print("ART_AUDIT",report)
    XCTAssertEqual(report.classified,slots.count)
    XCTAssertEqual(report.missingUsage+report.missingExa,0)
    var count = 0
    for (i,slot) in slots.enumerated() {
      let key = WordPhotos.key(slot.item,topics,slot.day,shows:fav,channels:ProcessInfo.processInfo.environment["INK_CHANNEL"] == "1")
      if let entry = records[key],let brief = entry.brief,let f = await photos.local(brief,remote:true) {
        XCTAssertEqual(entry.approvedID,f.credit.id)
        print("ART_OK",i,slot.item.title,key,f.credit.id,f.credit.source)
        let a = XCTAttachment(image:f.image)
        a.name="Art"+String(i);a.lifetime = .keepAlways;add(a)
        count += 1
      }
    }
    XCTAssertEqual(count,report.accepted)
    let cold = WordPhotoPlanner(photos:PhotoAgent(directory:images),file:archive)
    let (_, again) = try await cold.prepare(slots,interests:topics,vocabulary:s.photoVocabulary,shows:fav,channels:ProcessInfo.processInfo.environment["INK_CHANNEL"] == "1")
    print("ART_AGAIN",again)
    XCTAssertEqual(again.reused,300)
    XCTAssertEqual(again.exa+again.requests+again.searches,0)
  }
}

extension PracticeTests {
  func testConfirmedGalleryOnly() async throws {
    struct Saved: Encodable {
      var credit: PhotoCredit
      var bytes = Data()
      var updated = Date()
      var brief = PhotoBrief(subject:"word",search:"tree",preferred:"",requiredTitle:"tree")
      var verifiedFor: Set<String>?
    }
    let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:dir) }
    let agent = PhotoAgent(directory:dir)
    var saved = Saved(credit:try XCTUnwrap(Editions.credits.first))
    saved.credit.subject = "word"
    let file = dir.appendingPathComponent("sample.photo")
    func save() throws { try JSONEncoder().encode(saved).write(to:file,options:.atomic) }
    try save()
    let unverified = await agent.approvedGallery(["tree"])
    let sources = await agent.credits()
    XCTAssertTrue(unverified.isEmpty && sources.isEmpty)
    var term = Material(kind:.word,title:"tree",body:"a plant",example:"We planted a tree.")
    let tag = try XCTUnwrap(WordArtPolicy.fingerprint(term))
    term.example = "Expand the tree to reveal the folders."
    let other = try XCTUnwrap(WordArtPolicy.fingerprint(term))
    XCTAssertNotEqual(tag,other)
    saved.verifiedFor = [tag]
    try save()
    let different = await agent.approvedGallery([other])
    let confirmed = await agent.approvedGallery([tag])
    XCTAssertTrue(different.isEmpty)
    XCTAssertEqual(confirmed[saved.credit.id]?.brief,saved.brief)
    saved.updated = Date(timeIntervalSinceNow:-31*86400)
    try save()
    let expired = await agent.approvedGallery([tag])
    XCTAssertTrue(expired.isEmpty)
  }
}

extension PracticeTests {
  func testAvoidPhotographicDuplicates() throws {
    var first = try XCTUnwrap(Editions.credits.first)
    first.title = "Library interior VA1"
    func candidate(_ title:String, photographer:String) -> PhotoCandidate {
      var copy = first
      copy.title = title
      copy.author = photographer
      return PhotoCandidate(credit:copy,url:URL.temporaryDirectory,score:10,original:nil)
    }
    let options = [candidate("Library interior VA2",photographer:first.author),
                   candidate("Library interior shelves",photographer:first.author),
                   candidate("City library interior",photographer:"Second source")]
    let result = PhotoAgent.diverse(options,after:first)
    XCTAssertEqual(result.map(\.credit.title),["City library interior","Library interior shelves","Library interior VA2"])
  }
}

extension PracticeTests {
  func testFramingGate() throws {
    let frame = PhotoFrame(image:UIImage(),credit:try XCTUnwrap(Editions.credits.first))
    let item = SceneExamples.items[1]
    var reaction = frame.credit
    reaction.subject = "reaction"
    let shot = WordPhotoPlanner.Option(key:"reaction",item:item,
      frame:PhotoFrame(image:frame.image,credit:reaction),brief:Scenes.brief("reaction"))
    func verdict(_ style:WordPhotoPlanner.Framing, _ direct:Bool=true) -> WordPhotoPlanner.Verdict {
      .init(framing:style,i:0,visible:"eyes widen",direct:direct,safe:true,text:"",reason:"His eyes widen in surprise",score:5)
    }
    XCTAssertTrue(verdict(.reaction).accepted(shot))
    XCTAssertFalse(verdict(.generic).accepted(shot))
    XCTAssertFalse(verdict(.reaction,false).accepted(shot))
    XCTAssertFalse(verdict(.detail).accepted(shot))
  }
}

extension PracticeTests {
  @MainActor func testPreparedLibraryReadback() async throws {
    guard let count = ProcessInfo.processInfo.environment["INK_CHECK_SAVED"].flatMap(Int.init)
    else { throw XCTSkip("Read-only validation of a prepared simulator cache") }
    let store = Store()
    await store.start()
    let slots = await store.photoWindow().filter { !$0.review }
    let records = await store.photoPlanner.read()
    let photos = PhotoAgent()
    XCTAssertEqual(slots.count,300)
    var found = 0
    var identifiers = Set<String>()
    for slot in slots {
      let key = WordPhotos.key(slot.item,store.interests,slot.day)
      let record = try XCTUnwrap(records[key])
      guard let brief = record.brief else { continue }
      let frame = await photos.local(brief,remote:true)
      let image = try XCTUnwrap(frame)
      XCTAssertEqual(image.credit.id,record.approvedID)
      XCTAssertTrue(identifiers.insert(image.credit.id).inserted)
      found += 1
    }
    print("ART_READBACK",slots.count,found,WordPhotos.enabled)
    XCTAssertEqual(found,count)
  }
}

extension PracticeTests {
  @MainActor func testBlindCandidateFit() async throws {
    guard ProcessInfo.processInfo.environment["INK_PROFILE_TEST"] == "1" else { throw XCTSkip("Previous audit required") }
    let s = Store()
    await s.start()
    let slots = await s.photoWindow().filter { !$0.review }
    let dir = URL.cachesDirectory.appendingPathComponent("UnfilteredReplay")
    let photos = PhotoAgent(directory:dir.appendingPathComponent("WordPhotoAudit"))
    let worker = WordPhotoPlanner(photos:photos,file:dir.appendingPathComponent("audit.json"))
    let unfiltered = await worker.read()
    var sample = [WordPhotoPlanner.Option]()
    for slot in slots {
      let key = WordPhotos.key(slot.item,s.interests,slot.day,shows:[])
      guard let r = unfiltered[key],let b = r.brief,let f = await photos.local(b,remote:true) else { continue }
      XCTAssertEqual(r.approvedID,f.credit.id)
      sample.append(.init(key:key,item:slot.item,frame:f,brief:b))
    }
    XCTAssertEqual(sample.count,18)
    var report = PhotoReport()
    for o in sample {
      let (result,passed) = try await worker.verifyFit([o])
      report.bill(result)
      print("BLIND_RESULT",o.item.title,passed.contains(0))
    }
    let clips = URL.cachesDirectory.appendingPathComponent("ClipPreview")
    if FileManager.default.fileExists(atPath:clips.appendingPathComponent("plan.json").path) {
      let source = PhotoAgent(directory:clips.appendingPathComponent("Photos"))
      let plan = WordPhotoPlanner(photos:source,file:clips.appendingPathComponent("plan.json"))
      let archive = await plan.read()
      for item in SceneExamples.items.prefix(2) {
        let key = WordPhotos.key(item,SceneExamples.favorites,s.today,shows:SceneExamples.favorites)
        let brief = try XCTUnwrap(archive[key]?.brief)
        let frame = await source.local(brief,remote:true)
        let shot = try XCTUnwrap(frame)
        let (result,passed) = try await worker.verifyFit([.init(key:key,item:item,frame:shot,brief:brief)])
        report.bill(result)
        print("BLIND_CLIP",item.title,passed.contains(0))
      }
    }
    print("BLIND_COST",report)
  }
}

extension PracticeTests {
  func testReactionSelectionRejectsWrongRows() async throws {
    let response = """
      {"items":[{"i":0,"word":"fake","asset":"react-0","query":"shocked","directlyVisible":true},
      {"i":1,"word":"shocked","asset":"react-0","query":"shocked","directlyVisible":true},
      {"i":2,"word":"dread","asset":"react-0","query":"afraid","directlyVisible":false}]}
      """
    let planner = WordPhotoPlanner(client:Client(call:{_,_ in
      ["choices":[["message":["content":response]]]]
    }),file:URL.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let (_, selected) = try await planner.reactionChoices(SceneExamples.items,shows:["iShowSpeed"])
    XCTAssertEqual(Set(selected.keys),[1])
  }
}

extension PracticeTests {
  @MainActor func testRecheckInterestWindow() async throws {
    guard let folder = ProcessInfo.processInfo.environment["INK_REVISIT"].flatMap(UUID.init(uuidString:))
    else { throw XCTSkip("Prior audit and live provider required") }
    let store = Store()
    await store.start()
    let slots = await store.photoWindow().filter { !$0.review }
    let dir = URL.cachesDirectory.appendingPathComponent("InkAssessment").appendingPathComponent(folder.uuidString)
    let photos = PhotoAgent(directory:dir.appendingPathComponent("WordPhotoAudit"))
    let worker = WordPhotoPlanner(photos:photos,file:dir.appendingPathComponent("audit.json"))
    let favorites = ["iShowSpeed","Friends"]
    var base = await worker.read()
    XCTAssertEqual(slots.count,300)
    guard base.count == 300 else { XCTFail("Missing prior assessment");return }
    for slot in slots where WordArtPolicy.policy(for:slot.item) == .text {
      base.removeValue(forKey:WordPhotos.key(slot.item,store.interests,slot.day,shows:favorites))
    }
    try await worker.persist(base)
    let (art,report) = try await worker.prepare(slots,interests:store.interests,vocabulary:store.photoVocabulary,shows:favorites)
    print("INTEREST_RECHECK",report)
    XCTAssertEqual(report.reused,81)
    for (i,slot) in slots.enumerated() {
      let key = WordPhotos.key(slot.item,store.interests,slot.day,shows:favorites)
      if let r = art[key],let b = r.brief,let f = await photos.local(b,remote:true) {
        print("INTEREST_OK",i,slot.item.title,f.credit.id,f.credit.source)
        if f.credit.id.hasPrefix("clip-") {
          let a = XCTAttachment(image:f.image)
          a.name = "Example"+String(i);a.lifetime = .keepAlways;add(a)
        }
      }
    }
    let (_,cold) = try await worker.prepare(slots,interests:store.interests,vocabulary:store.photoVocabulary,shows:favorites)
    XCTAssertEqual(cold.reused,300)
    XCTAssertEqual(cold.requests+cold.exa+cold.searches,0)
    print("INTEREST_AGAIN",cold)
  }
}

extension PracticeTests {
  func testPublicReactionSources() {
    let html = """
      <script type="application/ld+json">{"image":[
        {"author":"Comic","contentUrl":"https://media1.giphy.com/media/1234567/giphy.webp","dateCreated":"2022-02-03 12:34:56"},
        {"author":"ComicFan","contentUrl":"https://media1.giphy.com/media/1234568/giphy.webp"},
        {"author":"Comic","contentUrl":"https://other.test/media/1234569/giphy.webp"},
        {"author":"Comic","contentUrl":"https://media1.giphy.com/media/1234567/giphy.webp"},
        {"author":"Comic","contentUrl":"https://media1.giphy.com/media/1234570/giphy.webp","dateCreated":"2999-02-03"},
        {"name":"Comic","contentUrl":"https://media1.giphy.com/media/1234571/giphy.webp"}
      ]}</script>
      """
    let item = Material(kind:.word,title:"amused",body:"entertained")
    func id(_ enabled:Bool,_ names:[String]) -> String {
      WordPhotos.key(item,[],"2026-12-21",shows:names,channels:enabled)
    }
    XCTAssertEqual(id(true,[]),id(false,[]))
    XCTAssertNotEqual(id(true,["Comic"]),id(false,["Comic"]))
    let rows = Scenes.channelResults(html,favorite:"Comic")
    XCTAssertEqual(rows.map(\.page.absoluteString),["https://giphy.com/gifs/1234567"])
    XCTAssertEqual(rows.first?.date,"2022-02-03")
    XCTAssertTrue(Scenes.channelResults(html,favorite:"Comedy").isEmpty)
    XCTAssertTrue(Scenes.channelResults(String(html.dropLast()),favorite:"Comic").isEmpty)
  }

  @MainActor func testUnseenPicturePairs() async throws {
    guard ProcessInfo.processInfo.environment["INK_UNSEEN"] == "1" else {
      throw XCTSkip("Live image review with a fixed, separate set of examples")
    }
    let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let worker = WordPhotoPlanner(photos:PhotoAgent(directory:dir),file:dir.appendingPathComponent("audit.json"))
    var report = PhotoReport()
    let cases = [
      ("ui-create","menu","Open the menu and choose a new repository.","upload","Upload the completed file."),
      ("ui-name","field","Enter the repository name in this field.","field","The cows are in the field."),
      ("ui-tabs","tab","I keep a separate tab open for each file.","tab","Please put my drink on the tab."),
      ("ui-filter","search","Use search to find a setting.","search","Police began a search for the missing boat."),
      ("ui-panels","sidebar","Open the second sidebar beside your code.","console","The console shows the program output."),
      ("ui-archive","download","Download the ZIP file here.","extract","Extract the downloaded ZIP file.")
    ]
    var seen = 0
    for (id,word,phrase,counter,other) in cases {
      let m = Material(kind:.word,title:word,body:"",example:phrase)
      guard let image = try? await worker.screen(id,key:id,item:m) else {
        print("UNSEEN_MISSING",id)
        continue
      }
      let sample = XCTAttachment(image:image.frame.image)
      sample.name = "Sample"+String(seen)
      sample.lifetime = .keepAlways
      add(sample)
      for (expected,item) in [(true,m),(false,Material(kind:.word,title:counter,body:"",example:other))] {
        let pick = WordPhotoPlanner.Option(key:id,item:item,frame:image.frame,brief:image.brief)
        let (output,allowed) = try await worker.verifyFit([pick])
        report.bill(output)
        print("UNSEEN_PAIR",seen,id,item.title,expected,allowed.contains(0),item.firstExample)
      }
      seen += 1
    }
    print("UNSEEN_COST",report)
    XCTAssertGreaterThanOrEqual(seen,3)
  }
}

extension PracticeTests {
  @MainActor func testClipSpecificity() async throws {
    guard ProcessInfo.processInfo.environment["INK_UNSEEN"] == "1" else { throw XCTSkip("Opt-in clip audit") }
    let store = Store()
    await store.start()
    let slots = await store.photoWindow().filter { !$0.review }
    var report = PhotoReport()
    for (name,names) in [("ChannelPreview",["iShowSpeed","Friends"]),("ClipPreview",SceneExamples.favorites)] {
      let folder = URL.cachesDirectory.appendingPathComponent(name)
      let agent = PhotoAgent(directory:folder.appendingPathComponent("Photos"))
      let worker = WordPhotoPlanner(photos:agent,file:folder.appendingPathComponent("plan.json"))
      let records = await worker.read()
      let control = name == "ClipPreview"
      let items = control ? Array(SceneExamples.items.prefix(2)) : slots.map(\.item).filter { ["confident","satisfaction"].contains($0.title) }
      XCTAssertEqual(items.count,2)
      for m in items {
        let k = WordPhotos.key(m,control ? names : store.interests,store.today,shows:names,channels:false)
        let b = try XCTUnwrap(records[k]?.brief)
        let frame = await agent.local(b,remote:true)
        let image = try XCTUnwrap(frame)
        var prompts = [m]
        if m.title == "shocked" {
          prompts += slots.map(\.item).filter { ["obvious","perfectly","incident","confidence"].contains($0.title) }
        }
        if m.title == "pivot" { prompts.append(SceneExamples.items[3]) }
        for item in prompts {
          let (result,kept) = try await worker.verifyFit([.init(key:k,item:item,frame:image,brief:b)])
          report.bill(result)
          print("SPECIFIC",m.title,item.title,kept.contains(0))
        }
      }
    }
    print("SPECIFIC_COST",report)
  }
}

extension PracticeTests {
  @MainActor func testGestureEvidence() async throws {
    guard ProcessInfo.processInfo.environment["INK_UNSEEN"] == "1" else { throw XCTSkip("Requires an opt-in real plan replay") }
    let store = Store()
    await store.start()
    let slots = await store.photoWindow().filter { !$0.review }
    let folder = URL.cachesDirectory.appendingPathComponent("ChannelPreview")
    let agent = PhotoAgent(directory:folder.appendingPathComponent("Photos"))
    let worker = WordPhotoPlanner(photos:agent,file:folder.appendingPathComponent("plan.json"))
    let records = await worker.read()
    let names = ["iShowSpeed","Friends"]
    var report = PhotoReport()
    for m in slots.map(\.item) {
      let key = WordPhotos.key(m,store.interests,store.today,shows:names,channels:false)
      guard let b = records[key]?.brief, let f = await agent.local(b,remote:true),
        f.credit.subject == "screen" else { continue }
      let (result,kept) = try await worker.verifyFit([.init(key:key,item:m,frame:f,brief:b)])
      report.bill(result)
      print("SCREEN_TEST",m.title,kept.contains(0))
    }
    print("SCREEN_COST",report)
    XCTAssertEqual(report.requests,14)
  }
}

extension PracticeTests {
  @MainActor func testColdTranscriptIndex() async throws {
    guard ProcessInfo.processInfo.environment["INK_BUILD_INDEX"]=="1" else{throw XCTSkip("Live opt-in catalogue check")}
    let store=Store()
    await store.start()
    let slots=await store.photoWindow().filter{!$0.review}
    XCTAssertEqual(slots.count,300)
    let dir=URL.cachesDirectory.appendingPathComponent("LineAudit").appendingPathComponent(UUID().uuidString)
    let archive=SpokenArchive(root:dir.appendingPathComponent("Index"))
    print("COLD_FOLDER",dir.lastPathComponent)
    XCTAssertFalse(FileManager.default.fileExists(atPath:dir.path))
    let terms=slots.map{$0.item.title.key}
    XCTAssertTrue(Set(terms).isSubset(of:store.photoVocabulary))
    let result=try await archive.collect(terms,sources:SpokenArchive.choices.filter{$0 != "The Simpsons"})
    print("TRANSCRIPTS",result.rows.count,result.hits,result.lookups,result.errors)
    try JSONEncoder().encode(result.rows).write(to:dir.appendingPathComponent("candidates.json"))
    for src in SpokenArchive.choices {
      let rows=result.rows.values.compactMap{$0.first{$0.series==src}}
      print("CATALOG",src,rows.count)
      if let l=rows.first{
        do{let f=try await archive.verified(l);print("CHECKED",src,l.quote,f.image.size)}
        catch{print("MISSING",src,error.localizedDescription)}
      }
    }
    XCTAssertEqual(result.hits,0)
  }
}

extension PracticeTests {
  @MainActor func testRealLineWindow() async throws {
    guard ProcessInfo.processInfo.environment["INK_LINE_TEST"]=="1" else {throw XCTSkip("Opt-in live cold test")}
    let store=Store()
    await store.start()
    let slots=await store.photoWindow().filter{!$0.review}
    try XCTSkipUnless(slots.count==300 && slots.allSatisfy{WordArtPolicy.policy(for:$0.item) != nil})
    let base=URL.cachesDirectory.appendingPathComponent("LineAudit").appendingPathComponent(UUID().uuidString)
    let dir=base.appendingPathComponent("WordPhotoAudit")
    let file=base.appendingPathComponent("audit.json")
    let sources=SpokenArchive.choices.filter{$0 != "The Simpsons"}
    let shows=["iShowSpeed","Friends"]
    let interests=["ai","software","product design","f1","startups"]
    let agent=PhotoAgent(directory:dir)
    let worker=WordPhotoPlanner(photos:agent,file:file)
    XCTAssertFalse(FileManager.default.fileExists(atPath:base.path))
    print("COLD_FOLDER",base.lastPathComponent)
    print("COLD_PROFILE",sources,shows,interests)
    for (i,s) in slots.enumerated() { print("COLD_TERM",i,s.day,s.item.title) }
    let (r,report)=try await worker.prepare(slots,interests:interests,vocabulary:store.photoVocabulary,shows:shows,channels:true,sources:sources)
    print("COLD_REPORT",report)
    XCTAssertEqual(report.reused+report.indexHits,0)
    XCTAssertEqual(report.missingUsage+report.missingExa,0)
    XCTAssertEqual(report.planned,300)
    XCTAssertLessThanOrEqual(report.exa+report.channelSearches,4)
    var shown=0
    for (i,s) in slots.enumerated(){
      let k=WordPhotos.key(s.item,interests,s.day,shows:shows,channels:true,sources:sources)
      let row=try XCTUnwrap(r[k])
      guard let b=row.brief else{continue}
      let local=await agent.local(b,remote:true)
      let f=try XCTUnwrap(local)
      XCTAssertEqual(f.credit.id,row.approvedID)
      if let line=row.line {
        XCTAssertTrue(SpokenLine.useful(line.quote,word:s.item.title.key))
        XCTAssertEqual(line.id,f.credit.id)
        XCTAssertEqual(line.url,f.credit.source)
      }
      print("COLD_OK",i,s.item.title,k,f.credit.subject,f.credit.id)
      shown+=1
    }
    XCTAssertEqual(shown,report.accepted)
    let restart=WordPhotoPlanner(photos:PhotoAgent(directory:dir),file:file)
    let (_,again)=try await restart.prepare(slots,interests:interests,vocabulary:store.photoVocabulary,shows:shows,channels:true,sources:sources)
    print("COLD_AGAIN",again)
    XCTAssertEqual(again.reused,300)
    XCTAssertEqual(again.requests+again.searches+again.exa+again.indexRequests+again.channelSearches,0)
  }
}

extension PracticeTests {
  func testTimedGrounding() throws {
    let clip = try XCTUnwrap(SpokenVideo.sources.first)
    let text = """
    1
    00:00:00,000 --> 00:00:02,000
    The agent can

    2
    00:00:02,100 --> 00:00:03,100
    plan a journey.

    3
    00:00:05,400 --> 00:00:08,000
    A planetoid is small.
    """
    let index = clip.index(Data(text.utf8))
    let result = try XCTUnwrap(index["plan"]?.first)
    XCTAssertEqual(index["plan"]?.count,1)
    XCTAssertEqual(result.quote,"The agent can plan a journey.")
    XCTAssertEqual(result.ms,2600)
    XCTAssertEqual(result.url,clip.link(2600))
    XCTAssertEqual(index["agent"]?.first?.ms,1000)
    XCTAssertNil(index["planet"])
    typealias E = SpokenArchive.Episode
    let info = E.Info(Key:"S06E01",Title:"Test",OriginalAirDate:"")
    func cue(_ time:Int,_ key:String="S06E01") -> E.Subtitle {
      E.Subtitle(Episode:key,RepresentativeTimestamp:time,StartTimestamp:100,EndTimestamp:160,Content:"We can plan a trip.",Language:"en")
    }
    let e = E(Episode:info,Subtitles:[cue(99),cue(110,"S06E02"),cue(115),cue(161)])
    let lines = e.entries(show:"Futurama",key:"S06E01",wanted:["plan"])
    XCTAssertEqual(lines["plan"]?.map(\.ms),[115])
    XCTAssertTrue(e.entries(show:"Futurama",key:"S06E02",wanted:["plan"]).isEmpty)
    XCTAssertEqual(lines["plan"]?.first?.picture,"https://morbotron.com/img/S06E01/115.jpg")
  }
  func testMemeTextOnly() throws {
    let html = """
    <img class='base-img' src='//i.imgflip.com/ab1234.jpg' alt='marketing | I don&#039;t like this design | image tagged developer,cat'>
    <img class='base-img' src='//wrong.example/abc123.jpg' alt='name | I enjoy design | image tagged cat'>
    """
    let result=SpokenArchive.memes(Data(html.utf8),terms:["marketing","developer","cat","design","sign"])
    XCTAssertEqual(Set(result.keys),["design"])
    XCTAssertEqual(result["design"]?.count,1)
    let item=try XCTUnwrap(result["design"]?.first)
    XCTAssertEqual(item.quote,"I don't like this design")
    XCTAssertEqual(item.url,"https://imgflip.com/i/ab1234")
    let task=SceneExamples.items[0]
    XCTAssertNotEqual(WordPhotos.key(task,[],"2026",sources:[]),WordPhotos.key(task,[],"2026",sources:["Memes"]))
    XCTAssertFalse(WordPhotoPlanner.EditorialCheck(sense:true,standalone:true,safe:true,visible:true,helps:false,detail:"a generic headshot").passed)
  }
  @MainActor func testReviewCurrentLines() async throws {
    guard ProcessInfo.processInfo.environment["INK_LINE_TEST"]=="1" else{throw XCTSkip("Live independent checks on isolated candidates")}
    let base=URL.cachesDirectory.appendingPathComponent("LinePreview")
    let original=base.appendingPathComponent("raw.json")
    let store=Store()
    await store.start()
    let slots=await store.photoWindow().filter{!$0.review}
    let source=SpokenArchive.choices.filter{$0 != "The Simpsons"}
    let interests=["ai","software","product design","f1","startups"]
    let shows=["iShowSpeed","Friends"]
    let agent=PhotoAgent(directory:base.appendingPathComponent("Photos"))
    let planner=WordPhotoPlanner(photos:agent,file:base.appendingPathComponent("audit.json"))
    var rows=try JSONDecoder().decode(WordPhotoPlanner.Records.self,from:Data(contentsOf:original))
    XCTAssertEqual(slots.count,300)
    XCTAssertEqual(rows.count,300)
    var items=[WordPhotoPlanner.LineImage]()
    var report=PhotoReport()
    for slot in slots {
      let m=slot.item
      let key=WordPhotos.key(m,interests,slot.day,shows:shows,channels:true,sources:source)
      let r=try XCTUnwrap(rows[key])
      guard let l=r.line,let b=r.brief else{continue}
      let f=await agent.local(b,remote:true)
      let frame=try XCTUnwrap(f)
      XCTAssertEqual(l.id,frame.credit.id)
      let task=WordPhotoPlanner.LineTask(key:key,term:m,choices:[l])
      items.append(.init(task:task,line:l,frame:frame))
    }
    XCTAssertFalse(items.isEmpty)
    let good=try await planner.auditLines(items,report:&report)
    for i in items {
      guard let checked = good[i.task.key] else {
        rows[i.task.key]=WordPhotoRecord(nil)
        continue
      }
      if i.line.isMeme, let note=checked.explanation {rows[i.task.key]?.sceneCue=note}
    }
    print("FINAL_REPORT",items.count,good.count,report)
    try await planner.persist(rows)
    XCTAssertEqual(report.missingUsage,0)
    let worker=WordPhotoPlanner(photos:PhotoAgent(directory:base.appendingPathComponent("Photos")),file:base.appendingPathComponent("audit.json"))
    let (_,warm)=try await worker.prepare(slots,interests:interests,vocabulary:store.photoVocabulary,shows:shows,channels:true,sources:source)
    print("FINAL_AGAIN",warm)
    XCTAssertEqual(warm.reused,300)
    XCTAssertEqual(warm.requests+warm.searches+warm.indexRequests+warm.channelSearches+warm.exa,0)
  }
}

extension PracticeTests {
  func testMemeExcerpt() {
    let meme=SpokenLine(series:"Memes",title:"Example",quote:"Who wrote this? Our developer did; ... ...",url:"",ms:-1)
    XCTAssertEqual(meme.excerpt(for:"developer"),"Our developer did")
    XCTAssertTrue(meme.complete)
    XCTAssertNil(meme.studySentence)
    let caption=SpokenLine(series:"Memes",title:"Example",quote:"WHO BROKE PRODUCTION? DEVELOPER; PRODUCT OWNER",url:"",ms:-1)
    XCTAssertNil(caption.studySentence)
    XCTAssertTrue(caption.transcript.contains("DEVELOPER"))
    XCTAssertEqual(SpokenLine(series:"Friends",title:"React",quote:"How do you react?",url:"",ms:1).studySentence,"How do you react?")
    XCTAssertFalse(SpokenLine(series:"Futurama",title:"Test",quote:"is doing nothing about it.",url:"",ms:1).complete)
    XCTAssertNil(SpokenVideo.time("10:78:01.999"))
    XCTAssertNil(SpokenVideo.time("10:no:01.999"))
  }
}

extension PracticeTests {
  func testLengthAfterContractions() {
    let s="It doesn't know to transfer deltas, and once you have accidentally committed any large blob into your history, then it's stuck there forever."
    XCTAssertEqual(SpokenLine.words(s).count,25)
    XCTAssertFalse(SpokenLine.useful(s,word:"transfer"))
    XCTAssertTrue(SpokenLine.useful("Can you transfer the data?",word:"transfer"))
  }
  @MainActor func testReadBackFinalPortfolio() async throws {
    guard ProcessInfo.processInfo.environment["INK_LINE_TEST"]=="1" else{throw XCTSkip("Isolated readback")}
    let base=URL.cachesDirectory.appendingPathComponent("LinePreview")
    let store=Store()
    await store.start()
    let slots=await store.photoWindow().filter{!$0.review}
    let sources=SpokenArchive.choices.filter{$0 != "The Simpsons"}
    let interests=["ai","software","product design","f1","startups"]
    let shows=["iShowSpeed","Friends"]
    let agent=PhotoAgent(directory:base.appendingPathComponent("Photos"))
    let planner=WordPhotoPlanner(photos:agent,file:base.appendingPathComponent("audit.json"))
    var rows=await planner.read()
    XCTAssertEqual(slots.count,300)
    XCTAssertEqual(rows.count,300)
    for slot in slots {
      let key=WordPhotos.key(slot.item,interests,slot.day,shows:shows,channels:true,sources:sources)
      if let id=rows[key]?.approvedID, !WordArtPolicy.permits(id,for:slot.item) {
        print("EDITOR_REJECT",slot.item.title,id)
        rows[key]=WordPhotoRecord(nil)
      }
    }
    try await planner.persist(rows)
    let (saved,report)=try await planner.prepare(slots,interests:interests,vocabulary:store.photoVocabulary,shows:shows,channels:true,sources:sources)
    print("PORTFOLIO_AGAIN",report)
    XCTAssertEqual(report.reused,300)
    XCTAssertEqual(report.requests+report.indexRequests+report.channelSearches+report.exa+report.searches,0)
    rows=saved
    var ids=Set<String>()
    var real=0
    for slot in slots {
      let m=slot.item
      let key=WordPhotos.key(m,interests,slot.day,shows:shows,channels:true,sources:sources)
      let r=try XCTUnwrap(rows[key])
      guard let b=r.brief else{XCTAssertNil(r.line);continue}
      let local=await agent.local(b,remote:true)
      let f=try XCTUnwrap(local)
      XCTAssertEqual(f.credit.id,r.approvedID)
      XCTAssertTrue(ids.insert(f.credit.id).inserted,m.title)
      if let l=r.line {
        XCTAssertTrue(SpokenLine.useful(l.quote,word:m.title.key),m.title)
        XCTAssertTrue(l.complete,m.title)
        XCTAssertTrue(WordArtPolicy.permits(l.id,for:m),m.title)
        XCTAssertEqual(l.id,f.credit.id)
        XCTAssertEqual(l.url,f.credit.source)
        real+=1
      }
    }
    print("FIXED_READBACK",slots.count,ids.count,real)
    XCTAssertGreaterThan(real,0)
  }
}

extension PracticeTests {
  @MainActor func testStrictMeaning() async throws {
    guard ProcessInfo.processInfo.environment["INK_LINE_TEST"]=="1" else{throw XCTSkip("Isolated readback")}
    let base=URL.cachesDirectory.appendingPathComponent("LinePreview")
    let store=Store()
    await store.start()
    let slots=await store.photoWindow().filter{!$0.review}
    let sources=SpokenArchive.choices.filter{$0 != "The Simpsons"}
    let interests=["ai","software","product design","f1","startups"]
    let shows=["iShowSpeed","Friends"]
    let agent=PhotoAgent(directory:base.appendingPathComponent("Photos"))
    let planner=WordPhotoPlanner(photos:agent,file:base.appendingPathComponent("audit.json"))
    var rows=await planner.read()
    XCTAssertEqual(slots.count,300)
    XCTAssertEqual(rows.count,300)

    var report=PhotoReport()
    var tasks=[WordPhotoPlanner.LineTask]()
    for slot in slots {
      let m=slot.item
      let key=WordPhotos.key(m,interests,slot.day,shows:shows,channels:true,sources:sources)
      if let line=rows[key]?.line {tasks.append(.init(key:key,term:m,choices:[line]))}
    }
    let good=try await planner.sameUse(tasks,report:&report)
    for task in tasks {
      guard let id=rows[task.key]?.approvedID else{continue}
      if !good.contains(task.key) || !WordArtPolicy.permits(id,for:task.term) {
        rows[task.key]=WordPhotoRecord(nil)
      }
    }
    print("SENSE_REPORT",tasks.count,good.count,report)
    XCTAssertGreaterThan(good.count,0)
    XCTAssertEqual(report.missingUsage,0)
    try await planner.persist(rows)
    let (_,warm)=try await planner.prepare(slots,interests:interests,vocabulary:store.photoVocabulary,shows:shows,channels:true,sources:sources)
    print("SENSE_AGAIN",warm)
    XCTAssertEqual(warm.reused,300)
    XCTAssertEqual(warm.requests+warm.searches+warm.indexRequests+warm.channelSearches+warm.exa,0)
  }
}

extension PracticeTests {
  @MainActor func testInkPackIsolation() async throws {
    let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:folder) }
    let worker = WordPhotoPlanner(file:folder.appendingPathComponent("private"))
    let pack = folder.appendingPathComponent("cache.json")
    let bytes = UIGraphicsImageRenderer(size:CGSize(width:360,height:240)).jpegData(withCompressionQuality:0.8) { ctx in
      UIColor.blue.setFill()
      ctx.fill(CGRect(x:0,y:0,width:360,height:240))
    }
    var term = Material(kind:.word,title:"site",body:"website",example:"I use the site.")
    let line = SpokenLine(series:"Memes",title:"Imgflip · example",quote:"The site is busy.",url:"https://imgflip.com/i/example",ms:-1,picture:"https://i.imgflip.com/example.jpg")
    let entry = InkCache.Entry(word:"site",fingerprint:try XCTUnwrap(WordArtPolicy.fingerprint(term)),line:line,
      digest:SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined(),bytes:bytes)
    try JSONEncoder().encode(InkCache(version:1,records:[entry])).write(to:pack)
    let count = try await worker.importInk(pack)
    XCTAssertEqual(count,1)
    let saved = await worker.inkFile
    let cache = try InkCache.read(saved).1
    XCTAssertNil(cache.frame(line,for:term,sources:[]))
    XCTAssertEqual(cache.frame(line,for:term,sources:["Memes"])?.credit.id,line.id)
    var other = line
    other.picture = "https://example.com/a"
    XCTAssertNil(cache.frame(other,for:term,sources:["Memes"]))
    term.example = "The building site is busy."
    XCTAssertNil(cache.frame(line,for:term,sources:["Memes"]))
    let bad = InkCache.Entry(word:entry.word,fingerprint:entry.fingerprint,line:line,digest:"invalid",bytes:bytes)
    try JSONEncoder().encode(InkCache(version:1,records:[bad])).write(to:pack)
    do { _ = try await worker.importInk(pack); XCTFail("corrupt pack") } catch {}
    XCTAssertEqual(try InkCache.read(saved).1.records.first?.digest,entry.digest)
    await worker.clear()
    XCTAssertFalse(FileManager.default.fileExists(atPath:saved.path))
  }

  @MainActor func testInkPrivateWindow() async throws {
    guard let path = ProcessInfo.processInfo.environment["INK_TEST_PACK"] else {
      throw XCTSkip("Optional local research cache")
    }
    let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let worker = WordPhotoPlanner(file:folder.appendingPathComponent("private"))
    let count = try await worker.importInk(URL(fileURLWithPath:path))
    let url = await worker.inkFile
    let stored = try InkCache.read(url).1
    let store = await makeStore()
    XCTAssertEqual(count,stored.records.count)
    for entry in stored.records {
      let term = try XCTUnwrap(store.index["单词/"+entry.word])
      let frame = try XCTUnwrap(stored.frame(entry.line,for:term,sources:[entry.line.series]))
      XCTAssertEqual(frame.credit.source,entry.line.url)
      XCTAssertNil(stored.frame(entry.line,for:term,sources:[]))
    }
    print("INK_PRIVATE_DECODE",count)
  }
}

extension PracticeTests {
  @MainActor func testFullLibraryAvailability() async throws {
    guard let path=ProcessInfo.processInfo.environment["INK_SHELF_PATH"] else { throw XCTSkip("Personal dictionary") }
    let folder=URL(fileURLWithPath:path)
    let list=folder.appendingPathComponent("dictionary-terms.json")
    guard FileManager.default.fileExists(atPath:list.path) else { throw XCTSkip("Full study list required") }
    let words=try JSONDecoder().decode([String].self,from:Data(contentsOf:list))
    XCTAssertEqual(words.count,Set(words).count)
    let store=await makeStore()
    let shelf=try InkShelf.open(folder.appendingPathComponent("approved.inkpack"))
    var eligible=0, approved=0, found=0
    for word in words {
      guard let item=store.index["单词/"+word],let fp=WordArtPolicy.fingerprint(item) else {
        print("INK_AVAIL",word,-1,0,0)
        continue
      }
      found+=1
      let rows=shelf.rows[fp] ?? []
      let lines=shelf.candidates(for:item,sources:SpokenArchive.allChoices)
      let reviewed=rows.contains { row in row.review != nil && lines.contains(row.line) }
      if reviewed { approved+=1 }
      if !lines.isEmpty { eligible+=1 }
      print("INK_AVAIL",word,rows.count,lines.count,reviewed ? 1 : 0)
    }
    print("INK_TOTAL",words.count,found,eligible,approved)
    XCTAssertGreaterThan(eligible,0)
    XCTAssertLessThanOrEqual(approved,eligible)
  }

  @MainActor func testShelfWindow() async throws {
    let env=ProcessInfo.processInfo.environment
    guard let dir=env["INK_SHELF_PATH"] else {throw XCTSkip("Local private corpus required")}
    let folder=URL(fileURLWithPath:dir)
    let complete=FileManager.default.fileExists(atPath:folder.appendingPathComponent("dictionary.flag").path)
    let source=folder.appendingPathComponent("run.inkpack")
    let words=try JSONDecoder().decode([String].self,from:Data(contentsOf:folder.appendingPathComponent("window.json")))
    let store=await makeStore()
    let base=URL.cachesDirectory.appendingPathComponent("ShelfReview").appendingPathComponent(UUID().uuidString)
    print("SHELF_BASE",base.path)
    let photos=PhotoAgent(directory:base.appendingPathComponent("WordPhotoAudit"))
    let file=base.appendingPathComponent("audit.json")
    let worker=WordPhotoPlanner(photos:photos,file:file)
    let (n,version)=try await worker.installShelf(source)
    let local=await worker.shelfFile
    let shelf=try InkShelf.open(local)
    let sources=FileManager.default.fileExists(atPath:folder.appendingPathComponent("dictionary.flag").path) ? SpokenArchive.allChoices : SpokenArchive.allChoices.filter({$0 != "iShowSpeed"})
    let shows=["iShowSpeed","Friends"], interests=["ai","software","product design","f1","startups"]
    var slots=[PhotoSlot]()
    var number=0
    var series=[String:Int]()
    for (i,w) in words.enumerated(){
      let m=try XCTUnwrap(store.index["单词/"+w])
      let day="2026-12-"+String(21+i/100)
      slots.append(PhotoSlot(item:m,day:day,review:false))
      let k=WordPhotos.key(m,interests,day,shows:shows,channels:true,sources:sources)
      let selected=shelf.candidates(for:m,sources:sources)
      XCTAssertFalse(selected.contains(where: { $0.isCover }))
      if !selected.isEmpty { number+=1 }
      print("SHELF_TERM",i,w,k,selected.count)
      for line in selected {
        series[line.series,default:0]+=1
        XCTAssertNil(shelf.frame(line,for:m,sources:sources.filter{$0 != line.series}))
        var changed=m
        changed.example="Another sense."
        XCTAssertNil(shelf.frame(line,for:changed,sources:sources))
      }
    }
    print("SHELF_INPUT",version,n,number,series)
    XCTAssertEqual(Set(words).count,300)
    XCTAssertEqual(slots.count,300)
    if complete {
      let rest=Set(shelf.rows.values.flatMap { $0.map(\.word) }).subtracting(words)
      XCTAssertGreaterThan(rest.count,1000)
      var found=0
      for word in rest {
        if let m=store.index["单词/"+word], let line=shelf.candidates(for:m,sources:sources).first {
          XCTAssertNotNil(shelf.frame(line,for:m,sources:sources))
          found+=1
          if found==25 {break}
        }
      }
      XCTAssertEqual(found,25)
      print("DICTIONARY",rest.count,found)
    } else {
      var bad=try Data(contentsOf:source)
      bad[bad.count-1] ^= 1
      XCTAssertThrowsError(try InkShelf(bad))
    }
    guard env["INK_SHELF_LIVE"]=="1" else{return}
    guard !Vault.get("DeepSeek").isEmpty else {throw Problem("Missing DeepSeek")}
    let result=try await worker.prepare(slots,interests:interests,vocabulary:store.photoVocabulary,shows:shows,channels:true,sources:sources)
    let (records,report)=result
    print("SHELF_REPORT",report)
    XCTAssertEqual(report.reused,0)
    XCTAssertEqual(report.planned,300)
    XCTAssertEqual(report.indexRequests,0)
    XCTAssertEqual(report.missingUsage+report.missingExa,0)
    var unique=Set<String>()
    for slot in slots {
      let m=slot.item
      let k=WordPhotos.key(m,interests,slot.day,shows:shows,channels:true,sources:sources)
      let row=try XCTUnwrap(records[k])
      guard let b=row.brief else{continue}
      let image=await photos.local(b,remote:true)
      let actual=try XCTUnwrap(image)
      XCTAssertEqual(actual.credit.id,row.approvedID)
      XCTAssertTrue(unique.insert(actual.credit.id).inserted)
      if let l=row.line {
        XCTAssertTrue(shelf.candidates(for:m,sources:sources).contains(l))
        XCTAssertEqual(l.url,actual.credit.source)
        XCTAssertEqual(l.id,row.approvedID)
      }
      print("SHELF_OK",m.title,k,actual.credit.id)
    }
    XCTAssertEqual(unique.count,report.accepted)
    let checker=WordPhotoPlanner(photos:PhotoAgent(directory:base.appendingPathComponent("WordPhotoAudit")),
      client:Client(call:{ _,_ in XCTFail("Replay must not call providers");throw Tutor.invalid }),file:file)
    let (_,again)=try await checker.prepare(slots,interests:interests,vocabulary:store.photoVocabulary,shows:shows,channels:true,sources:sources)
    print("SHELF_REPEAT",again)
    XCTAssertEqual(again.reused,300)
  }
}

extension PracticeTests {
  @MainActor func testReviewedShelfReplay() async throws {
    guard let path=ProcessInfo.processInfo.environment["INK_SHELF_PATH"] else {throw XCTSkip("Local audit required")}
    let folder=URL(fileURLWithPath:path)
    let base=URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let words=try JSONDecoder().decode([String].self,from:Data(contentsOf:folder.appendingPathComponent("window.json")))
    let store=await makeStore()
    let photos=PhotoAgent(directory:base.appendingPathComponent("WordPhotoAudit"))
    let worker=WordPhotoPlanner(photos:photos,client:Client(call:{ _,_ in
      XCTFail("Cannot fetch on reviewed replay")
      throw Tutor.invalid
    }),file:base.appendingPathComponent("audit.json"))
    _=try await worker.installShelf(folder.appendingPathComponent("run.inkpack"))
    try FileManager.default.copyItem(at:folder.appendingPathComponent("Cold/WordPhotoAudit"),to:base.appendingPathComponent("WordPhotoAudit"))
    let cold=try JSONDecoder().decode([String:WordPhotoRecord].self,from:Data(contentsOf:folder.appendingPathComponent("Cold/audit.json")))
    let sources=FileManager.default.fileExists(atPath:folder.appendingPathComponent("dictionary.flag").path) ? SpokenArchive.allChoices : SpokenArchive.allChoices.filter({$0 != "iShowSpeed"})
    let shows=["iShowSpeed","Friends"], interests=["ai","software","product design","f1","startups"]
    var slots=[PhotoSlot](), reviewed=cold, ids=Set<String>()
    var count=0,blocked=0
    for (i,w) in words.enumerated() {
      let m=try XCTUnwrap(store.index["单词/"+w])
      let day="2026-12-"+String(21+i/100)
      slots.append(PhotoSlot(item:m,day:day,review:false))
      let k=WordPhotos.key(m,interests,day,shows:shows,channels:true,sources:sources)
      let record=try XCTUnwrap(cold[k])
      guard let id=record.approvedID else {continue}
      if !WordArtPolicy.permits(id,for:m) {
        reviewed[k]=WordPhotoRecord(nil)
        blocked+=1
        continue
      }
      XCTAssertTrue(ids.insert(id).inserted)
      let brief=try XCTUnwrap(record.brief)
      let frame=await photos.local(brief,remote:true)
      XCTAssertEqual(frame?.credit.id,id)
      if let line=record.line {
        XCTAssertEqual(line.id,id)
        XCTAssertEqual(line.url,frame?.credit.source)
        count+=1
      }
    }
    let expected=try JSONDecoder().decode([String:WordPhotoRecord].self,from:Data(contentsOf:folder.appendingPathComponent("Curated.json")))
    XCTAssertEqual(reviewed.compactMapValues(\.approvedID),expected.compactMapValues(\.approvedID))
    try await worker.persist(reviewed)
    let (_,report)=try await worker.prepare(slots,interests:interests,vocabulary:store.photoVocabulary,shows:shows,channels:true,sources:sources)
    print("SHELF_REVIEWED",ids.count,count,blocked,report)
    XCTAssertEqual(report.reused,300)
    XCTAssertEqual(report.requests+report.searches+report.indexRequests+report.channelSearches+report.exa,0)
  }
}

extension PracticeTests {
  @MainActor func testShelfSupplement() async throws {
    let env=ProcessInfo.processInfo.environment
    guard let path=env["INK_SHELF_PATH"],env["INK_SHELF_LIVE"]=="1" else{throw XCTSkip("Private follow-up")}
    let folder=URL(fileURLWithPath:path)
    let base=URL.cachesDirectory.appendingPathComponent("ShelfReview").appendingPathComponent(UUID().uuidString)
    print("SUPPLEMENT_BASE",base.path)
    let worker=WordPhotoPlanner(photos:PhotoAgent(directory:base.appendingPathComponent("WordPhotoAudit")),file:base.appendingPathComponent("audit.json"))
    _=try await worker.installShelf(folder.appendingPathComponent("following.inkpack"))
    let previous=try JSONDecoder().decode(WordPhotoPlanner.Records.self,from:Data(contentsOf:folder.appendingPathComponent("Curated.json")))
    let words=try JSONDecoder().decode([String].self,from:Data(contentsOf:folder.appendingPathComponent("window.json")))
    let store=await makeStore()
    let shows=["iShowSpeed","Friends"], interests=["ai","software","product design","f1","startups"]
    let expanded=FileManager.default.fileExists(atPath:folder.appendingPathComponent("dictionary.flag").path)
    let sources=expanded ? SpokenArchive.allChoices : SpokenArchive.allChoices.filter({$0 != "iShowSpeed"})
    var entries=[(String,Material)]()
    for (i,w) in words.enumerated() {
      let m=try XCTUnwrap(store.index["单词/"+w])
      let key=WordPhotos.key(m,interests,"2026-12-"+String(21+i/100),shows:shows,channels:true,sources:sources)
      let old=try XCTUnwrap(previous[key])
      if old.approvedID==nil {entries.append((key,m))}
    }
    var report=PhotoReport(),added=WordPhotoPlanner.Records()
    try await worker.prepareLines(entries,sources:expanded ? sources : ["Formula 1",InkShelf.source],shows:shows,interests:interests,report:&report,records:&added,publish:{ _,_ in })
    print("SUPPLEMENT",entries.count,report)
    for (k,m) in entries where added[k]?.approvedID != nil { print("SUPPLEMENT_OK",m.title,k) }
    XCTAssertEqual(report.errors+report.indexRequests+report.missingUsage,0)
  }
}

extension PracticeTests {
  @MainActor func testShelfInterestContrast() async throws {
    let env=ProcessInfo.processInfo.environment
    guard let path=env["INK_SHELF_PATH"],env["INK_SHELF_LIVE"]=="1" else{throw XCTSkip("Live ranking comparison")}
    let folder=URL(fileURLWithPath:path)
    let shelf=try InkShelf.open(folder.appendingPathComponent("run.inkpack"))
    let words=try JSONDecoder().decode([String].self,from:Data(contentsOf:folder.appendingPathComponent("window.json")))
    let store=await makeStore()
    let client=Client()
    var tasks=[WordPhotoPlanner.LineTask]()
    for word in words {
      let m=try XCTUnwrap(store.index["单词/"+word])
      let lines=WordPhotoPlanner.candidates(shelf.candidates(for:m,sources:["Friends","The Simpsons",InkShelf.source]))
      guard Set(lines.map(\.series)).count==2 else{continue}
      tasks.append(.init(key:word,term:m,choices:lines))
    }
    let rankRoot=URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:rankRoot) }
    let memory=SpokenArchive(root:rankRoot)
    print("CONTRAST_SIZE",tasks.count)
    XCTAssertFalse(tasks.isEmpty)
    var total=PhotoReport()
    for start in stride(from:0,to:tasks.count,by:8) {
      let group=Array(tasks.dropFirst(start).prefix(8))
      for (index,interest) in ["Friends","The Simpsons","Friends"].enumerated(){
        let (answer,ranked)=try await WordPhotoPlanner.rankLines(group,client:client,interests:[interest],archive:memory,version:shelf.version)
        if let answer { total.bill(answer) }
        print("PREFERENCE_REQUEST",index,answer != nil)
        for row in group {
          let top=ranked.first(where:{$0.key==row.key})?.choices.first
          print("PREFERENCE",index,row.key,top?.series ?? "None")
        }
      }
    }
    XCTAssertEqual(total.missingUsage,0)
    print("CONTRAST_COST",total)
  }
}

extension PracticeTests {
  func testReviewScope() {
    let a=InkShelf.profile(["AI","design"],["Friends"])
    XCTAssertEqual(a,InkShelf.profile(["design","ai"],["Friends"]))
    let check=InkShelf.Review(profile:a,cue:"A choice.",reviewedAt:500)
    XCTAssertTrue(check.applies(a,now:Date(timeIntervalSince1970:501)))
    XCTAssertFalse(check.applies(a,now:Date(timeIntervalSince1970:499)))
    XCTAssertFalse(check.applies(a,now:Date(timeIntervalSince1970:500+7*86400)))
    XCTAssertFalse(check.applies(InkShelf.profile(["AI","design"],[]),now:Date(timeIntervalSince1970:501)))
    XCTAssertFalse(check.applies(InkShelf.profile(["AI","f1"],["Friends"]),now:Date(timeIntervalSince1970:501)))
  }
}

extension PracticeTests {
  @MainActor func testApprovedLibraryImport() async throws {
    guard let path=ProcessInfo.processInfo.environment["INK_SHELF_PATH"] else {throw XCTSkip("Private library required")}
    let url=URL(fileURLWithPath:path).appendingPathComponent("approved.inkpack")
    guard FileManager.default.fileExists(atPath:url.path) else {throw XCTSkip("No editor export")}
    let base=URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:base)}
    let store=await makeStore()
    let photos=PhotoAgent(directory:base.appendingPathComponent("WordPhotoAudit"))
    let worker=WordPhotoPlanner(photos:photos,client:Client(call:{ _,_ in
      XCTFail("Exact reviewed match should be local"); throw Tutor.invalid
    }),file:base.appendingPathComponent("test.json"))
    _=try await worker.installShelf(url)
    let file=await worker.shelfFile
    let shelf=try InkShelf.open(file)
    let shows=["iShowSpeed","Friends"], interests=["ai","software","product design","f1","startups"]
    let profile=InkShelf.profile(interests,shows)
    let eligible=shelf.rows.values.joined().filter{$0.review?.applies(profile)==true}
    XCTAssertFalse(eligible.isEmpty)
    if let player = shelf.rows.values.joined().first(where:{$0.line.isPlayerFrame}) {
      let term=try XCTUnwrap(store.index["单词/"+player.word])
      let frame=try XCTUnwrap(shelf.frame(player.line,for:term,sources:SpokenArchive.allChoices))
      XCTAssertEqual(frame.credit.id,player.line.id)
      XCTAssertFalse(frame.credit.author.contains("Cover"))
      print("REPLAY_FRAME",player.word,player.line.stamp,frame.credit.source)
    }
    let inputs=try eligible.map{ row in (row.word,try XCTUnwrap(store.index["单词/"+row.word])) }
    var report=PhotoReport(), records=WordPhotoPlanner.Records()
    try await worker.prepareLines(inputs,sources:SpokenArchive.allChoices,shows:shows,interests:interests,report:&report,records:&records,publish:{_,_ in})
    XCTAssertEqual(report.priorReviews,eligible.count)
    XCTAssertEqual(report.requests+report.errors,0)
    for r in eligible {
      let record=try XCTUnwrap(records[r.word])
      let brief=try XCTUnwrap(record.brief)
      let img=await photos.local(brief,remote:true)
      XCTAssertEqual(img?.credit.id,r.line.id)
      XCTAssertEqual(img?.credit.source,r.line.url)
      XCTAssertEqual(record.sceneCue,r.review?.cue)
    }
    print("REVIEW_IMPORT",shelf.count,eligible.count,records.count,report)
  }
}

extension PracticeTests {
  func testLinkedLibraryRefresh() async throws {
    guard let path=ProcessInfo.processInfo.environment["INK_SHELF_PATH"] else {throw XCTSkip("Requires signed fixture")}
    let base=URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:base)}
    let worker=WordPhotoPlanner(file:base.appendingPathComponent("state"))
    let link=base.appendingPathComponent("selected.inkpack")
    try FileManager.default.copyItem(at:URL(fileURLWithPath:path).appendingPathComponent("run.inkpack"),to:link)
    let first=try await worker.installShelf(link,link:true)
    try Data("invalid".utf8).write(to:link)
    do {_=try await worker.refreshLinkedShelf();XCTFail("invalid replacement")} catch {}
    let local=await worker.shelfFile
    XCTAssertEqual(try InkShelf.open(local).version,first.1)
    try FileManager.default.removeItem(at:link)
    try FileManager.default.copyItem(at:URL(fileURLWithPath:path).appendingPathComponent("approved.inkpack"),to:link)
    let next=try await worker.refreshLinkedShelf()
    XCTAssertEqual(next?.1,try InkShelf.open(link).version)
    XCTAssertNotEqual(first.1,next?.1)
    try await worker.unlinkShelf()
    let refreshed=try await worker.refreshLinkedShelf()
    XCTAssertNil(refreshed)
  }

  func testDiverseBackupsKeepLeadAndOrder() {
    let choices=["Formula 1","Formula 1","Friends","Friends","Fireship","Memes"].enumerated().map { i,source in
      SpokenLine(series:source,title:"Test",quote:"An example for checking order.",url:"https://example.com/\(i)",ms:i)
    }
    XCTAssertEqual(WordPhotoPlanner.varied(choices).map(\.ms),[0,2,4,5,1,3])
    XCTAssertEqual(WordPhotoPlanner.varied([]),[])
    XCTAssertEqual(WordPhotoPlanner.varied([choices[0]]),[choices[0]])
  }

  func testFollowShotOrigin() {
    var line=SpokenLine(series:"iShowSpeed",title:"Replay",quote:"Let me repair this car.",url:"https://youtu.be/BLzEp1ODVHA?t=6652",ms:6652000,track:"player:"+String(repeating:"a",count:40)+":after:664")
    XCTAssertTrue(InkShelf.trusted(line))
    XCTAssertEqual(line.stamp,"1:50:52")
    XCTAssertTrue(line.followsSpeech)
    line.track=line.track.replacingOccurrences(of:":after:",with:":")
    XCTAssertFalse(InkShelf.trusted(line))
    line.track="player:"+String(repeating:"a",count:40)+":after:663"
    XCTAssertFalse(InkShelf.trusted(line))
  }

  func testPlayerFrameOrigin() {
    var line=SpokenLine(series:"iShowSpeed",title:"Replay",quote:"We explore the pyramid.",url:"https://youtu.be/1BwqkxTBNWI?t=147",ms:147000,track:"player:"+String(repeating:"a",count:40)+":14")
    XCTAssertTrue(InkShelf.trusted(line))
    XCTAssertFalse(line.isCover)
    line.picture="https://i.ytimg.com/vi/1BwqkxTBNWI/hqdefault.jpg"
    XCTAssertFalse(InkShelf.trusted(line))
    line.track="transcript:original"
    XCTAssertTrue(line.isCover)
    XCTAssertTrue(InkShelf.trusted(line))
  }

  @MainActor func testCreatorFrameAudit() async throws {
    let env=ProcessInfo.processInfo.environment
    guard env["INK_SHELF_LIVE"]=="1",let path=env["INK_SHELF_PATH"] else { throw XCTSkip("Opt-in creator check") }
    let url=URL(fileURLWithPath:path).appendingPathComponent("run.inkpack")
    let base=URL.cachesDirectory.appendingPathComponent(UUID().uuidString)
    let store=await makeStore()
    let worker=WordPhotoPlanner(photos:PhotoAgent(directory:base.appendingPathComponent("WordPhotoAudit")),file:base.appendingPathComponent("audit.json"))
    let term=try XCTUnwrap(store.index["单词/explore"])
    let shows=["iShowSpeed","Friends"], interests=["ai","software","product design","f1","startups"]
    let key=WordPhotos.key(term,interests,"2026-12-22",shows:shows,channels:true,sources:SpokenArchive.allChoices)
    _=try await worker.installShelf(url)
    var report=PhotoReport(), records=WordPhotoPlanner.Records()
    try await worker.prepareLines([(key,term)],sources:SpokenArchive.allChoices,shows:shows,interests:interests,report:&report,records:&records,publish:{_,_ in})
    print("FRAME_CHECK",base.path,key,report,records[key]?.line?.url ?? "no source")
    XCTAssertGreaterThan(report.requests,0)
    XCTAssertEqual(report.errors,0)
  }
}

extension PracticeTests {
  @MainActor func testInspectPlayerEvidence() async throws {
    let env=ProcessInfo.processInfo.environment
    guard env["INK_SHELF_LIVE"]=="1",let path=env["INK_SHELF_PATH"] else { throw XCTSkip("Opt-in frame evaluation") }
    let shelf=try InkShelf.open(URL(fileURLWithPath:path).appendingPathComponent("run.inkpack"))
    let store=await makeStore()
    let row=try XCTUnwrap(shelf.rows.values.joined().first(where:{$0.line.isPlayerFrame}))
    let term=try XCTUnwrap(store.index["单词/"+row.word])
    let frame=try XCTUnwrap(shelf.frame(row.line,for:term,sources:SpokenArchive.allChoices))
    let pair=WordPhotoPlanner.LineImage(task:.init(key:row.word,term:term,choices:[row.line]),line:row.line,frame:frame)
    let (answer,check)=try await WordPhotoPlanner.finalCheck(pair,client:Client())
    var report=PhotoReport()
    report.bill(answer)
    let result=try XCTUnwrap(check)
    print("FRAME_DIAG",row.line.url,result,report)
    XCTAssertEqual(report.missingUsage,0)
  }
}

extension PracticeTests {
  func testTimedCreatorAndClip() {
    let track="capture:"+String(repeating:"a",count:64)+":489:497"
    func sample(_ t:Int, _ video:String="NMyul5DZB0M", _ quote:String="I had a full inventory.") -> SpokenLine {
      SpokenLine(series:"iShowSpeed", title:"Minecraft", quote:quote, url:"https://youtu.be/"+video+"?t="+String(t),ms:t*1000,track:track)
    }
    let selected=sample(492)
    XCTAssertTrue(InkShelf.trusted(selected))
    XCTAssertFalse(selected.isCover)
    XCTAssertFalse(InkShelf.trusted(sample(498)))
    XCTAssertTrue(selected.nearby(sample(497)))
    XCTAssertFalse(selected.nearby(selected))
    XCTAssertFalse(selected.nearby(sample(495,"42_2ox253G8")))
    XCTAssertFalse(selected.nearby(sample(495,"NMyul5DZB0M","Different quote.")))
    XCTAssertFalse(sample(489).nearby(sample(497)))
    var clip=SpokenLine(series:"The Big Bang Theory", title:"s02e16_seg02_clip_03",quote:"Don't sit in his spot.",url:"https://huggingface.co/datasets/allenai/Molmo2-TVQA/blob/26b689f73ee942349e06944bf746b6c77ae1724b/tvqa_preprocessed_subtitles.jsonl#L1417",ms:12667,episode:"S02E16",track:"tvqa:s02e16_seg02_clip_03:39")
    XCTAssertTrue(InkShelf.trusted(clip))
    clip.track="tvqa:s02e16_seg02_clip_03:38"
    XCTAssertFalse(InkShelf.trusted(clip))
  }
}

extension PracticeTests {
  func testStudyClueExcludesReviewNotes() {
    XCTAssertFalse(WordPhotoPlanner.learnerFacing("The caption is natural and specific."))
    XCTAssertFalse(WordPhotoPlanner.learnerFacing("Presenter beside a Python editor and terminal."))
    XCTAssertTrue(WordPhotoPlanner.learnerFacing("Speed is how fast something moves."))
  }
}

extension PracticeTests {
  @MainActor func testCombinedDailyBudget() async throws {
    let s = await makeStore()
    let yesterday = Day.add(s.today,-7)
    let words = Array(s.catalog.filter(\.isTerm).prefix(230))
    var a = s.data
    a.plan = Plan(daily: 30, total: 230, reviewLimit: 200)
    for (i,m) in words.enumerated() {
      a.attempts.append(Attempt(item:m.id,day:yesterday,mode:.meaning,rating:1,title:m.title))
      a.memory[Memory.key(m.id,.meaning)] = Memory.project(m.id,.meaning,yesterday,1,nil)
      if i == 0 { a.memory[Memory.key(m.id,.dictation)] = Memory.project(m.id,.dictation,yesterday,1,nil) }
    }
    XCTAssertTrue(s.save(a,library:true))
    XCTAssertEqual(s.reviewWords.count,200)
    XCTAssertEqual(s.deferredReviews,30)
    XCTAssertEqual(s.newSlots,0)
    XCTAssertTrue(s.schedule.cards.isEmpty)
    let card = try XCTUnwrap(s.todayCards.first)
    XCTAssertTrue(s.record(card,2,question:"",response:nil,answer:"",correct:nil))
    XCTAssertTrue(s.record(card,1,question:"",response:nil,answer:"",correct:nil))
    XCTAssertEqual(s.wordsDone,1)
    XCTAssertEqual(s.reviewWords.count,199)
    XCTAssertEqual(s.deferredReviews,30)
    XCTAssertEqual(s.newSlots,0)
    XCTAssertEqual(s.learned,0)
    s.today = Day.add(s.today,1)
    XCTAssertEqual(s.wordsDone,0)
    XCTAssertEqual(s.reviewWords.count,200)
  }

  @MainActor func testLookupsAndReviewsShareOneLimit() async throws {
    let s = await makeStore()
    let yesterday = Day.add(s.today,-6)
    let words = Array(s.catalog.filter(\.isTerm).prefix(12))
    var a = s.data
    a.plan = Plan(daily: 2, reviewLimit: 3)
    for m in words.prefix(3) {
      a.attempts.append(Attempt(item:m.id,day:yesterday,mode:.meaning,rating:1,title:m.title))
      a.memory[Memory.key(m.id,.meaning)] = Memory.project(m.id,.meaning,yesterday,1,nil)
    }
    XCTAssertTrue(s.save(a,library:true))
    let firstCard = s.todayCards.first?.id
    for m in words.suffix(6) {
      s.markWord(DictionaryEntry(word:m.title),sentence:"A sample.",known:false,automatic:true)
    }
    XCTAssertEqual(s.encountered.count,2)
    XCTAssertEqual(s.todayCards.count,5)
    XCTAssertEqual(s.reviewWords.count,3)
    XCTAssertEqual(s.newSlots,2)
    XCTAssertEqual(s.todayCards.first?.id,firstCard)
    let late = try XCTUnwrap(words.last)
    s.markWord(DictionaryEntry(word:late.title),sentence:"A sample.",known:false)
    XCTAssertEqual(s.encountered.count,3)
    for _ in 0..<5 {
      let card = try XCTUnwrap(s.todayCards.first)
      XCTAssertTrue(s.record(card,3,question:"",response:nil,answer:"",correct:nil))
    }
    XCTAssertEqual(s.wordsDone,5)
    XCTAssertEqual(s.learned,2)
    XCTAssertEqual(s.encountered.map(\.item.id),[late.id])
    XCTAssertTrue(s.todayCards.isEmpty)
    s.today = Day.add(s.today,1)
    XCTAssertEqual(s.schedule.cards.first?.item.id,late.id)
  }

  @MainActor func testDriveRestoreAndConflict() async throws {
    let s = await makeStore()
    let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:folder)}
    XCTAssertThrowsError(try DriveFolder(folder))
    let provider = try DriveFolder(folder,requireCloud:false)
    let card = try XCTUnwrap(s.todayCards.first)
    XCTAssertTrue(s.record(card,2,question:"",response:nil,answer:"",correct:true))
    s.bookmark(card.item)
    let first = try provider.append(s.data,replacing:[])
    XCTAssertThrowsError(try provider.append(Archive(),replacing:[]))
    let copy = try provider.read(first)
    let second = try provider.append(copy,replacing:[first.id])
    XCTAssertEqual(StudyVersion.heads(try provider.versions()),[second.id])
    XCTAssertEqual(copy.attempts.map(\.id),s.data.attempts.map(\.id))
    XCTAssertEqual(copy.memory[card.id]?.due,s.data.memory[card.id]?.due)
    var broken = try DriveFolder.payload(copy)
    broken[broken.count - 1] ^= 1
    XCTAssertThrowsError(try DriveFolder.decode(broken))
    let other = await makeStore()
    XCTAssertTrue(other.restoreStudy(copy,revision:other.data.revision))
    XCTAssertTrue(other.data.saved.contains(card.item.id))
    XCTAssertFalse(other.restoreStudy(Archive(),revision:0))
    XCTAssertEqual(other.wordsDone,1)
    let rebooted = Store(file:other.file)
    await rebooted.start()
    XCTAssertEqual(rebooted.wordsDone,1)
    XCTAssertEqual(rebooted.data.saved,other.data.saved)
  }
}

extension PracticeTests {
  @MainActor func testDriveHistoryAndBranches() async throws {
    let s = await makeStore()
    let first = try XCTUnwrap(s.todayCards.first)
    s.bookmark(first.item)
    let original = s.data
    XCTAssertTrue(s.restoreStudy(Archive(),revision:s.data.revision))
    let recovery = try XCTUnwrap(s.drive.recovery.first)
    let local = try DriveFolder(s.drive.recoveryFolder,requireCloud:false)
    XCTAssertEqual(try local.read(recovery).saved,original.saved)
    let next = try local.append(original,replacing:[recovery.id])
    XCTAssertEqual(StudyVersion.successor(of:recovery.id,in:[recovery,next]),next)
    let other = StudyVersion(id:UUID(),parents:[recovery.id],date:Date(),url:next.url,uploaded:true)
    XCTAssertNil(StudyVersion.successor(of:recovery.id,in:[recovery,next,other]))
    XCTAssertNil(StudyVersion.successor(of:other.id,in:[recovery,next]))
    var corrupt = try DriveFolder.payload(original)
    corrupt[38] ^= 4
    XCTAssertThrowsError(try DriveFolder.decode(corrupt))
  }
}

extension PracticeTests {
  @MainActor func testWordDetailIndex() {
    let material = Material(kind:.word, title:"session", body:"会话",example:"Start another session.")
    let notes = WordNotes(material,sentence:material.firstExample)
    XCTAssertEqual(notes.examples.first?.first,material.firstExample)
    XCTAssertGreaterThanOrEqual(notes.examples.count,3)
    XCTAssertEqual(Set(notes.examples.map{$0[0].lowercased()}).count,notes.examples.count)
    XCTAssertTrue(notes.entry?.definitions.contains { $0.samples.contains("a filming session") } == true)
    XCTAssertTrue(notes.near["the time during which a school holds classes"]?.contains("academic term") == true)
    XCTAssertNil(notes.near["a meeting devoted to a particular activity"])
    XCTAssertTrue(notes.entry?.phrases.contains {$0.first == "practice session"} == true)
    XCTAssertTrue(notes.entry?.relatives.contains("sessional") == true)
    let custom = Material(kind:.word,title:"very-unlisted-example",body:"自定义词条",example:"My example.\nMy example.\nA new example.")
    XCTAssertEqual(WordNotes(custom,sentence:custom.firstExample).examples.count,2)
  }
}

extension PracticeTests {
  @MainActor func testStudyListExampleAudit() async throws {
    guard ProcessInfo.processInfo.environment["RUN_ENTRY_AUDIT"] == "1" else { throw XCTSkip("Offline content audit") }
    let store = await makeStore()
    var materials = store.catalog.filter { WordArtPolicy.policy(for:$0) != nil }
    // The personal list includes an imported inflection. Never package its private sentence.
    if !materials.contains(where: { $0.title.key == "criteria" }) {
      let entry = try XCTUnwrap(DictionaryEntry.find("criteria"))
      materials.append(Material(kind:.word,title:"criteria",body:entry.zh))
    }
    XCTAssertEqual(materials.count, 15000)
    var counts = [0,0,0,0], related = 0, senses = 0
    for m in materials {
      autoreleasepool {
        let info = WordNotes(m,sentence:m.firstExample)
        counts[min(3,info.examples.count)] += 1
        if !info.near.isEmpty { related += 1 }
        if let entry = info.entry, !entry.definitions.isEmpty { senses += 1 }
      }
    }
    XCTAssertEqual(counts[0],0)
    print("Offline examples (0, 1, 2, 3+)",counts,"near",related,"senses",senses)
  }
}

extension PracticeTests {
  func testPhraseGlossLabels() {
    XCTAssertEqual(WordNotes.phraseGloss("[体]训练课"), "体育 · 训练课")
    XCTAssertEqual(WordNotes.phraseGloss(" n. 摇滚乐演奏 "), "名词 · 摇滚乐演奏")
    XCTAssertEqual(WordNotes.phraseGloss("[经] 午后的行情"), "经济 · 午后的行情")
    for value in ["", "[体]", "[未知]原文", "n.d.", "会议 [法]", "in session"] {
      XCTAssertEqual(WordNotes.phraseGloss(value), value)
    }
  }

  func testEntryTranslationsFollowExactSentences() throws {
    let item = Material(kind:.word,title:"a unique test expression",body:"fixture",
      example:"This is the first line.\nThis is the second line.")
    var notes = WordNotes(item,sentence:item.firstExample)
    let lesson = SenseLesson(originals:[
      .init(sentence:"This is the second line.",translation:"这是第二行。"),
      .init(sentence:"An unrelated sentence.",translation:"这一句不能套用。")],
      usage:"",examples:[],comparisons:[])
    notes.translate(lesson)
    XCTAssertEqual(notes.examples[0][1],"")
    XCTAssertEqual(notes.examples[1][1],"这是第二行。")
    XCTAssertNotEqual(WordNotes.cacheURL(item,item.firstExample),WordNotes.cacheURL(item,"Changed"))
    let old = Data(#"{"usage":"Example","examples":[],"comparisons":[]}"#.utf8)
    let decoded = try JSONDecoder().decode(SenseLesson.self,from:old)
    XCTAssertNil(decoded.caution)
    XCTAssertNil(decoded.originals)
  }
}

extension PracticeTests {
  func testSenseTranslationIdentityAndValidation() throws {
    let lesson = EntrySource.example("session", "How long is the tutoring session?")
    let gym = EntrySource.example("session", "After a gym session.")
    let sense = try XCTUnwrap(WordSense(["n", [String](), "a meeting", ["a session of parliament"]]))
    let other = try XCTUnwrap(WordSense(["n", [String](), "a meeting", ["a private session"]]))
    XCTAssertNotEqual(EntrySource.sense("session", sense).key, EntrySource.sense("session", other).key)
    XCTAssertNotEqual(gym.key, lesson.key)
    let first = EntryBatch.Row(id: 0, source: lesson.text, chinese: "这节辅导课多长时间？")
    let second = EntryBatch.Row(id: 1, source: gym.text, chinese: "健身后。")
    let inputs = [lesson, gym]
    let values = try XCTUnwrap(EntryBatch(translations: [second,first]).checked(inputs))
    XCTAssertEqual(values[lesson.key], first.chinese)
    XCTAssertEqual(values[gym.key], second.chinese)
    XCTAssertNil(EntryBatch(translations: [first,first]).checked(inputs))
    XCTAssertNil(EntryBatch(translations: [first]).checked(inputs))
    XCTAssertNil(EntryBatch(translations: [first,second]).checked([gym,lesson]))
    XCTAssertNil(EntryBatch(translations: [.init(id:0,source:lesson.text,chinese:"No translation")]).checked([lesson]))
  }

  func testEntryTranslationsRespectOriginalsAndLocalData() throws {
    let item = Material(kind:.word,title:"session",body:"会话",example:"Start a new session.")
    var notes = WordNotes(item, sentence:item.firstExample)
    notes.entry = DictionaryEntry()
    notes.entry?.definitions = [
      try XCTUnwrap(WordSense(["n", ["学期"], "a school term"])),
      try XCTUnwrap(WordSense(["n", [String](), "a meeting"]))
    ]
    notes.contextual = 1
    notes.examples = [[item.firstExample,"",""], ["A training session.","训练课",""], ["A tutoring session.","",""]]
    let missing = notes.missingTranslations(item.title)
    XCTAssertEqual(missing.map(\.text), ["a meeting", item.firstExample, "A tutoring session."])
    notes.applyTranslations([missing[0].key:"会议", missing[1].key:"开启新会话。", missing[2].key:"辅导课"],word:item.title)
    XCTAssertTrue(notes.missingTranslations(item.title).isEmpty)
    XCTAssertEqual(notes.entry?.definitions.first?.translations,["学期"])
    XCTAssertEqual(notes.examples.map{$0[1]},["开启新会话。","训练课","辅导课"])
  }
}

extension PracticeTests {
  @MainActor func testThreeDayTranslationAudit() async throws {
    guard ProcessInfo.processInfo.environment["RUN_THREE_DAY_TRANSLATIONS"] == "1" else {
      throw XCTSkip("Opt-in paid DeepSeek evaluation")
    }
    let folder = URL.cachesDirectory.appendingPathComponent("EntryAudit")
    let words = try JSONDecoder().decode([String].self, from: Data(contentsOf: folder.appendingPathComponent("window.json")))
    let store = await makeStore()
    var state = store.data
    state.plan.daily = 100
    state.plan.total = 15000
    state.lists = ["Window": words.map { "单词/" + $0 }]
    state.learner = LearningState(source: "list/Window")
    XCTAssertTrue(store.save(state))
    let slots = await store.studyWindow()
    XCTAssertEqual(slots.count, 300)
    XCTAssertEqual(Set(slots.map { $0.item.title.key }),Set(words))
    XCTAssertEqual(Dictionary(grouping:slots,by: \.day).values.map(\.count).sorted(),[100,100,100])
    print("PLAN", slots.count, slots.prefix(4).map { $0.item.title })
    guard slots.count == 300, !Vault.get("DeepSeek").isEmpty else { XCTFail("Missing schedule or API key"); return }
    let pages = try await EntryPreparation.pages(slots)
    let inputs = pages.flatMap(\.missing)
    let before = await EntryTranslator.shared.cached(inputs)
    print("PREPARE", inputs.count, before.count)
    let left = try await EntryPreparation.run(pages, tutor:store.tutor, workers:6)
    let after = await EntryTranslator.shared.cached(inputs)
    let rows: [JSON] = pages.map { p in
      let details: [JSON] = zip(p.sources, p.existing).map { u, local in
        let builtin = EntryBatch.valid(local)
        return ["key":u.key,"kind":u.kind,"source":u.text,"pos":u.part,"examples":u.context,
          "zh":builtin ? local : (after[u.key] ?? ""),
          "origin":builtin ? "existing" : (before[u.key] != nil ? "cached" : (after[u.key] != nil ? "new" : "missing"))]
      }
      return ["word":p.word,"day":p.day,"details":details]
    }
    try JSONSerialization.data(withJSONObject:rows).write(to:folder.appendingPathComponent("result.json"),options:.atomic)
    print("FINISHED",after.count,left)
    XCTAssertEqual(left,0)
    XCTAssertTrue(store.data.attempts.isEmpty)
  }
}

extension PracticeTests {
  @MainActor func testTranslationQualityCheck() async throws {
    guard ProcessInfo.processInfo.environment["RUN_THREE_DAY_TRANSLATIONS"] == "1" else {
      throw XCTSkip("Opt-in paid translation quality evaluation")
    }
    struct QA: Decodable {
      struct Issue: Decodable { let id:Int; let reason:String; let fix:String }
      let issues: [Issue]
      let checked: [Int]
    }
    let folder = URL.cachesDirectory.appendingPathComponent("EntryAudit")
    let pages = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("result.json"))) as? [JSON])
    var rows = [JSON]()
    for page in pages {
      for var line in page["details"] as? [JSON] ?? [] where line["origin"] as? String != "existing" {
        line["word"] = page["word"]
        line["id"] = rows.count
        rows.append(line)
      }
    }
    print("QUALITY",rows.count)
    let size = 22
    let issues = try await withThrowingTaskGroup(of: [QA.Issue].self) { group in
      var result = [QA.Issue]()
      for start in stride(from:0,to:rows.count,by:size) {
        if start >= 6*size { result += try await group.next() ?? [] }
        let chunk = Array(rows[start..<min(start+size,rows.count)]).map { $0.filter { !["key","origin"].contains($0.key) } }
        group.addTask {
          let qa:QA = try await Tutor().ask("Chinese bilingual quality audit", """
          Check EACH row as a strict bilingual textbook editor. Judge the Chinese zh against that row's English source only, word, pos, examples. For sense, accept concise equivalents, do not require translating examples. For sentence, check its entire meaning, idiom, register, real domain, subject, numbers, negation and omissions. Flag mistranslations, wrong word senses, serious misleading ambiguities or clearly unnatural wording. Ignore equally good alternate phrasing, transliteration of names and minor stylistic preferences. For each row check specific fidelity issues, including reversed comparison, confusing a person with money, confusion of sports tactics with hardware, inverted subject/object, false idioms. Return {"checked":[the original numeric id for EVERY input in order],"issues":[{"id":original numeric id,"reason":"brief Chinese reason","fix":"complete corrected translation in Simplified Chinese"}]}. Only include issues. Never renumber IDs.
          """, ["rows":chunk]) { (a:QA) in
            a.checked == Array(start..<(start+chunk.count)) && a.issues.allSatisfy { $0.id >= start && $0.id < start+chunk.count }
          }
          print("CHECKED",start,chunk.count,qa.checked.count)
          return qa.issues
        }
      }
      for try await chunk in group { result += chunk }
      return result
    }
    let flags:[JSON] = issues.map { issue in
      var row = rows[issue.id]
      row["reason"] = issue.reason
      row["fix"] = issue.fix
      return row
    }
    try JSONSerialization.data(withJSONObject:flags).write(to:folder.appendingPathComponent("quality.json"))
    print("FLAGGED",flags.count)
  }
}

extension PracticeTests {
  func testLessonQualificationAndEcho() throws {
    var word = Material(kind:.word,title:"screen",body:"篮球中的掩护",
      example:"Why did they switch on the screen instead of fighting through it?", topic:"Basketball")
    let ball = EntrySource.lesson(word)
    word.topic = "Computer"
    let device = EntrySource.lesson(word)
    XCTAssertNotEqual(ball.key,device.key)
    let related = "Why did they fight through the screen instead of switching?"
    XCTAssertNotEqual(ball.sentence(related).key,device.sentence(related).key)
    let different = "How do you screen job applicants?"
    XCTAssertEqual(ball.sentence(different).key,device.sentence(different).key)
    let line = EntrySource.example("distance","400\u{a0}km")
    let rows = EntryBatch(translations:[.init(id:0,source:"400 km",chinese:"400 公里")])
    XCTAssertNotNil(rows.checked([line]))
    XCTAssertNil(rows.checked([.example("distance","40 km")]))
  }

  func testPrefetchJoinsOpenEntryAndPersists() async throws {
    let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = EntryTranslator(directory:folder)
    let unit = EntrySource.example("yield","The field yielded ten tons.")
    let page = EntryPreparation.Page(day:"today",word:"yield",sources:[unit],existing:[""])
    let calls = expectation(description:"Only a single request")
    calls.expectedFulfillmentCount = 1
    calls.assertForOverFulfill = true
    let t = Tutor(client:Client(call:{ _,_ in
      calls.fulfill()
      try await Task.sleep(for:.milliseconds(100))
      let text = #"{"translations":[{"id":0,"source":"The field yielded ten tons.","chinese":"这块田产出了十吨。"}]}"#
      return ["choices":[["message":["content":text]]]]
    }))
    async let run = EntryPreparation.run([page,page],tutor:t,service:cache)
    async let read = cache.fill([unit],tutor:t)
    let (missing,values) = try await (run,read)
    XCTAssertEqual(missing,0)
    XCTAssertEqual(values[unit.key],"这块田产出了十吨。")
    let offline = Tutor(client:Client(call:{ _,_ in XCTFail("Unexpected API request");throw Tutor.invalid }))
    let warm = try await EntryPreparation.run([page],tutor:offline,service:EntryTranslator(directory:folder))
    XCTAssertEqual(warm,0)
    await fulfillment(of:[calls],timeout:2)
  }
}

extension PracticeTests {
  @MainActor func testAskHistoryRoundTrip() async throws {
    let s = await makeStore()
    var legacy = s.data
    legacy.messages = [Message(user: true, text: "first question", localOnly: false),
                       Message(user: false, text: "first reply", localOnly: false)]
    let old = try JSONDecoder().decode(Archive.self, from: JSONEncoder().encode(legacy))
    XCTAssertNil(old.askHistory)
    XCTAssertTrue(s.save(old))
    let first = s.data.askID
    s.agent.input = "unsent"
    s.agent.shareReviews = true
    s.agent.search = true
    s.agent.keywords = "private"
    s.agent.context = s.todayCards.first?.item
    XCTAssertTrue(s.openAsk())
    XCTAssertTrue(s.agent.input.isEmpty && s.agent.keywords.isEmpty)
    XCTAssertNil(s.agent.context)
    XCTAssertFalse(s.agent.shareReviews || s.agent.search)
    let second = s.data.askID
    XCTAssertNotEqual(first, second)
    var next = s.data
    next.messages = [Message(user: true, text: "second question", localOnly: false),
                     Message(user: false, text: "second reply", localOnly: false)]
    next.lastApplied = "receipt"
    XCTAssertTrue(s.save(next))
    XCTAssertTrue(s.data.ownsReceipt)
    XCTAssertTrue(s.renameAsk(first, to: "Vocabulary"))
    XCTAssertTrue(s.openAsk(first))
    XCTAssertFalse(s.data.ownsReceipt)
    XCTAssertEqual(s.agent.input, "unsent")
    XCTAssertEqual(s.data.messages.map(\.text), old.messages.map(\.text))
    XCTAssertEqual(StudyTools.conversation(s.data.messages).map(\.text), ["first question", "first reply"])
    XCTAssertEqual(s.data.revision, legacy.revision)
    let reboot = Store(file: s.file)
    await reboot.start()
    XCTAssertEqual(reboot.data.activeAsk.name, "Vocabulary")
    XCTAssertEqual(reboot.data.conversations.count, 2)
    let exported = try DriveFolder.decode(DriveFolder.payload(reboot.data))
    XCTAssertTrue(exported.messages.isEmpty)
    XCTAssertNil(exported.askHistory)
    XCTAssertTrue(reboot.restoreStudy(exported, revision: reboot.data.revision))
    XCTAssertEqual(reboot.data.conversations.count, 2)
    XCTAssertTrue(reboot.openAsk(second))
    XCTAssertEqual(reboot.data.messages.first?.text, "second question")
    XCTAssertTrue(reboot.deleteAsk(first))
    XCTAssertFalse(reboot.openAsk(first))
    XCTAssertEqual(reboot.data.messages.count, 2)
    XCTAssertTrue(reboot.deleteAsk(second))
    XCTAssertTrue(reboot.data.conversations.isEmpty)
  }

  @MainActor func testAskHistoryGuards() async throws {
    let s = await makeStore()
    s.agent.status = "sending"
    XCTAssertFalse(s.openAsk())
    XCTAssertFalse(s.deleteAsk(s.data.askID))
    s.agent.status = ""
    var next = s.data
    next.pending = Batch(revision: next.revision, items: [])
    XCTAssertTrue(s.save(next))
    XCTAssertFalse(s.openAsk())
    XCTAssertEqual(s.data.pending?.id, next.pending?.id)
  }
}

extension PracticeTests {
  @MainActor func testPairedMacProgress() async throws {
    let store = await makeStore()
    let file = store.file
    let inbox = file.appendingPathExtension("inbox")
    defer {
      for url in [file, inbox, file.appendingPathExtension("outbox"), store.drive.recoveryFolder] {
        try? FileManager.default.removeItem(at: url)
      }
    }
    let term = try XCTUnwrap(store.base.first(where: \.isTerm))
    let prior = Day.add(store.today, -1)
    let id = UUID()
    var incoming = Archive()
    incoming.plan = Plan(daily: 100, reviewLimit: 2)
    incoming.plan.total = 15000
    incoming.mac = MacStudy(id: id, day: store.today, article: nil, reviewOrder: [], focus: [],
      tasks: ["choice":[term.id]], positions:["choice":1])
    incoming.attempts = [
      Attempt(item:term.id, day:prior, mode:.meaning, rating:3, title:term.title, macCredit:.new),
      Attempt(item:term.id, day:store.today, mode:.meaning, rating:3, title:term.title, macCredit:.review),
      Attempt(item:"usage/test", day:store.today, mode:.gap, rating:3, title:"example", macCredit:.review)
    ]
    incoming.materials = [Material(id:"usage/test",kind:.word,title:"example",body:"An example")]
    let packet = MacEnvelope(parent:nil,revision:0,source:"",study:incoming)
    try JSONEncoder().encode(packet).write(to:inbox)
    store.receiveMacStudy()
    XCTAssertEqual(store.data.mac?.id,id)
    XCTAssertEqual(store.wordsDone,2)
    XCTAssertEqual(store.first.count,1)
    XCTAssertEqual(store.newSlots,100)
    XCTAssertEqual(store.reviewedToday,2)
    XCTAssertEqual(PracticeDay(store).progress(.choice),"1/1")
    XCTAssertEqual(store.drive.recovery.count,1)
    let m = try XCTUnwrap(store.todayCards.first)
    XCTAssertTrue(store.record(m,3,question:"",response:nil,answer:"",correct:nil))
    let out = try JSONSerialization.jsonObject(with:Data(contentsOf:file.appendingPathExtension("outbox"))) as? [String:Any]
    XCTAssertEqual((out?["attempts"] as? [Any])?.count,1)
    XCTAssertNil(out?["messages"])
    XCTAssertNil(out?["live"])
    try JSONEncoder().encode(packet).write(to:inbox)
    store.receiveMacStudy()
    XCTAssertEqual(store.data.attempts.count,4)
    XCTAssertEqual(store.wordsDone,3)
  }
}

extension PracticeTests {
  func testCardMemoryBoundAndExpiry() throws {
    var cache = CardService.Cache()
    let now = Date()
    let image = Data(repeating: 11, count: 300_000)
    for i in 0..<10_000 { cache.insert(image, key: String(i), now: now) }
    XCTAssertLessThanOrEqual(cache.bytes, 8_000_000)
    XCTAssertLessThanOrEqual(cache.count, 32)
    XCTAssertNil(cache.get("0", now: now))
    XCTAssertEqual(cache.get("9999", now: now), image)
    XCTAssertNil(cache.get("9999", now: now.addingTimeInterval(901)))
    cache.insert(Data(), key: "missing", now: now)
    XCTAssertEqual(cache.get("missing", now: now), Data())
    XCTAssertNil(cache.get("missing", now: now.addingTimeInterval(61)))
    for n in 0..<100 { cache.insert(Data(), key: String(n), now: now) }
    XCTAssertEqual(cache.count, 32)
    XCTAssertEqual(cache.bytes, 0)
    XCTAssertNil(CardService.endpoint("http://example.org"))
    XCTAssertNil(CardService.endpoint("https://me:token@example.org"))
    XCTAssertNotNil(CardService.endpoint("https://example.org"))
  }

  @MainActor func testOneCardServer() async throws {
    #if targetEnvironment(simulator)
    let root = URL.cachesDirectory.appendingPathComponent("CardTest")
    let path = root.appendingPathComponent("items.json")
    guard FileManager.default.fileExists(atPath: path.path) else {
      throw XCTSkip("Local signed fixture not provisioned")
    }
    let items = try JSONDecoder().decode([Material].self, from: Data(contentsOf: path))
    let diagramPath = root.appendingPathComponent("diagrams.json")
    let diagrams = FileManager.default.fileExists(atPath: diagramPath.path)
      ? try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: diagramPath)) : []
    XCTAssertTrue(diagrams.isSubset(of: Set(items.map { $0.id })))
    let server = "http://127.0.0.1:8784"
    let client = CardService()
    for item in items {
      do {
        let picture = try await client.picture(for: item, server: server, sources: SpokenArchive.allChoices)
        XCTAssertNotNil(picture, item.title)
        XCTAssertNotNil(picture?.frame.image.cgImage)
        if diagrams.contains(item.id) {
          XCTAssertEqual(picture?.frame.credit.source, "")
          XCTAssertNil(picture?.line)
          XCTAssertFalse(try XCTUnwrap(picture?.cue).isEmpty)
        } else {
          XCTAssertTrue(picture?.frame.credit.source.hasPrefix("https://") == true)
        }
      } catch { XCTFail("Failed to load \(item.title): \(error)") }
    }
    let sample = try XCTUnwrap(items.first)
    let blob = try Data(contentsOf: root.appendingPathComponent("sample"))
    var other = sample
    other.example = "An unrelated example."
    XCTAssertThrowsError(try CardService.decode(blob, for: other, sources: SpokenArchive.allChoices))
    XCTAssertThrowsError(try CardService.decode(blob, for: sample, sources: []))
    var damaged = blob
    damaged[damaged.count - 1] ^= 1
    XCTAssertThrowsError(try CardService.decode(damaged, for: sample, sources: SpokenArchive.allChoices))
    let missing = try await client.picture(for: other, server: server, sources: SpokenArchive.allChoices)
    XCTAssertNil(missing)
    print("Verified signed responses:", items.count)
    #endif
  }
}
