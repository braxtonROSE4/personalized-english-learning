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
