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
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw XCTSkip("Live integration requires explicit opt-in")
    }
    let keys = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    try FileManager.default.removeItem(at: url)
    for name in ["DeepSeek", "Exa"] { if let key = keys[name] { try Vault.put(name, key) } }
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
  @MainActor func testLiveLearnerTools() async throws {
    try await Task { @MainActor in try await self.liveToolScenarios() }.value
  }
  @MainActor private func liveToolScenarios() async throws {
    guard ProcessInfo.processInfo.environment["RUN_AGENT_UI"] == "1" else {
      throw XCTSkip("Requires live DeepSeek")
    }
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
        XCTAssertEqual(b.change?.confirm, false)
        XCTAssertTrue(s.stageResult(b, fromAgent: false, record: result.message))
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
