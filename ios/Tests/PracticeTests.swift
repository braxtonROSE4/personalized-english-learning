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
