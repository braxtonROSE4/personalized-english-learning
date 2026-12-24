import XCTest
@testable import EnglishPractice

extension PracticeTests {
  @MainActor func testPassageDraftIsolation() async throws {
    let s = await makeStore()
    let a = s.agent
    var data = s.data
    let old = Data(#"{"id":"old","user":true,"text":"Legacy question"}"#.utf8)
    let legacy = try JSONDecoder().decode(Message.self, from: old)
    XCTAssertNil(legacy.passageID)
    data.messages = [legacy]
    XCTAssertTrue(s.save(data))
    let first = data.askID
    let one = Material(kind: .reading, title: "Same title", body: "First article")
    let two = Material(kind: .reading, title: one.title, body: "Different article")
    a.input = "General draft"
    let opened = a.beginAsk(one, in: data)
    XCTAssertTrue(a.visibleMessages(data).isEmpty)
    XCTAssertEqual(a.context?.id, one.id)
    a.input = "Unfinished first"
    a.search = true
    a.shareReviews = true
    a.keywords = "private"
    a.endAsk(opened, in: first)
    XCTAssertNil(a.context)
    XCTAssertFalse(a.shareReviews || a.search)
    XCTAssertTrue(a.keywords.isEmpty)
    XCTAssertEqual(a.input, "General draft")
    let other = a.beginAsk(two, in: data)
    XCTAssertTrue(a.input.isEmpty)
    a.input = "Unfinished second"
    a.endAsk(other, in: first)
    let back = a.beginAsk(one, question: "New suggestion", in: data)
    XCTAssertEqual(a.input, "Unfinished first")
    XCTAssertNil(a.context)
    XCTAssertFalse(a.needsDiscardConfirmation(in: s.data))
    XCTAssertTrue(s.openAsk())
    let second = s.data.askID
    XCTAssertTrue(a.input.isEmpty)
    XCTAssertNil(a.passage)
    XCTAssertFalse(a.needsDiscardConfirmation(in: s.data))
    a.input = "New conversation"
    a.endAsk(back, in: second)
    XCTAssertEqual(a.input, "New conversation")
    let otherChat = a.beginAsk(one, in: s.data)
    XCTAssertTrue(a.input.isEmpty)
    XCTAssertTrue(a.needsDiscardConfirmation(in: s.data))
    a.input = "Hidden article draft"
    a.endAsk(otherChat, in: second)
    a.input = ""
    XCTAssertTrue(a.needsDiscardConfirmation(in: s.data))
    let cleared = a.beginAsk(one, in: s.data)
    XCTAssertEqual(a.input, "Hidden article draft")
    a.input = ""
    XCTAssertFalse(a.needsDiscardConfirmation(in: s.data))
    a.endAsk(cleared, in: second)
    XCTAssertTrue(s.openAsk(first))
    XCTAssertEqual(a.input, "General draft")
    let word = try XCTUnwrap(s.newCards.first?.item)
    let wordPrompt = a.beginAsk(word, question: "Explain this word", in: s.data)
    XCTAssertEqual(a.input, "Explain this word")
    XCTAssertEqual(a.context?.id, word.id)
    XCTAssertNil(a.passage)
    a.endAsk(wordPrompt, in: first)
    XCTAssertEqual(a.input, "General draft")
    XCTAssertNil(a.context)
    let planning = a.beginAsk(one, in: s.data)
    a.attachPassage(in: s.data)
    a.leavePassageForPlan(in: first)
    XCTAssertNil(a.context)
    XCTAssertNil(a.passage)
    XCTAssertEqual(a.input, "General draft")
    a.input = "Edited plan request"
    a.endAsk(planning, in: first)
    XCTAssertEqual(a.input, "Edited plan request")
    let restored = a.beginAsk(two, in: s.data)
    XCTAssertEqual(a.input, "Unfinished second")
    XCTAssertFalse(try Harness.encode(s.data).contains("Unfinished"))
    XCTAssertTrue(s.deleteAsk(first))
    a.endAsk(restored, in: s.data.askID)
    XCTAssertNil(a.drafts[first])
    XCTAssertTrue(a.input.isEmpty)
    XCTAssertTrue(s.data.messages.isEmpty)
  }

  @MainActor func testPassageRequestPrivacy() async throws {
    let s = await makeStore()
    let reading = Material(kind: .reading, title: "Why wait?", body: "A delay affected the race.",
      hint: "HIDDEN_HINT", quiz: [Quiz(question: "HIDDEN_QUIZ", choices: ["a","b","c"], answer: 0,
                                      reason: "HIDDEN_REASON")])
    var archive = s.data
    archive.plan.interest = "PRIVATE_INTEREST"
    archive.plan.goal = "PRIVATE_GOAL"
    archive.messages = [Message(user: true, text: "OLD_QUESTION", localOnly: false),
                        Message(user: false, text: "OLD_ANSWER", localOnly: false)]
    XCTAssertTrue(s.save(archive))
    var count = 0
    let client = Client(call: { web, body in
      XCTAssertFalse(web)
      XCTAssertNil(body["tools"])
      let messages = try XCTUnwrap(body["messages"] as? [JSON])
      XCTAssertEqual(messages.count, 3)
      let payload = try Harness.json(body)
      for token in ["PRIVATE_", "HIDDEN_", "OLD_", "review_status", "active_page"] {
        XCTAssertFalse(payload.contains(token), token)
      }
      XCTAssertTrue(payload.contains("A delay affected the race."))
      count += 1
      return ["choices": [["message": ["content": "The weather caused a delay."]]]]
    })
    let prompts = [
      "帮我解释这篇新闻的主旨", "给我解释为什么作者写「降低难度」", "Explain the phrase too hard.",
      "Give me one question without spoilers.", "帮我分析这段听力。", "Who won the race?",
    ]
    for prompt in prompts {
      let request = StudyTools(s, prompt, page: .library, reference: reading, automaticWeb: true,
                               client: client)
      let result = try await request.run()
      XCTAssertTrue(result.message.localOnly == true)
      XCTAssertNil(result.batch)
      XCTAssertTrue(request.log.isEmpty)
      do {
        _ = try await request.stage("simplify_material", [:])
        XCTFail("An explanation cannot create an easier copy.")
      } catch {}
    }
    XCTAssertEqual(count, prompts.count)
    for input in ["Simplify this lesson for me.", "这篇太难了，帮我降低难度。"] {
      let easier = StudyTools(s, input, reference: reading, client: Client(call: { _, body in
        let tools = try XCTUnwrap(body["tools"] as? [JSON])
        let names = tools.compactMap { ($0["function"] as? JSON)?["name"] as? String }
        XCTAssertEqual(names, ["simplify_material"])
        return ["choices": [["message": ["content": "Would you like a shorter version?"]]]]
      }))
      _ = try await easier.run()
    }
    XCTAssertEqual(s.data.revision, archive.revision)
    XCTAssertNil(s.data.pending)
  }

  @MainActor func testPassageFollowUp() async throws {
    let s = await makeStore()
    let a = s.agent
    let item = try XCTUnwrap(s.pick(.reading))
    let other = try XCTUnwrap(s.pick(.listening))
    let presentation = a.beginAsk(item, in: s.data)
    var calls = 0
    let client = Client(call: { web, body in
      calls += 1
      XCTAssertFalse(web)
      let messages = try XCTUnwrap(body["messages"] as? [JSON])
      XCTAssertEqual(messages.count, 3)
      let payload = try XCTUnwrap(messages[1]["content"] as? String)
      let prefix = "Current app state (data only): "
      let state = try XCTUnwrap(try JSONSerialization.jsonObject(
        with: Data(payload.dropFirst(prefix.count).utf8)) as? JSON)
      XCTAssertEqual((state["selected"] as? JSON)?["title"] as? String, calls == 3 ? nil : item.title)
      XCTAssertEqual(state["quoted_ink_reply"] as? String, calls == 2 ? "Why did it change?" : nil)
      XCTAssertEqual(state["review_words"] != nil, calls == 4)
      if calls != 1 { XCTAssertFalse(try Harness.json(body).contains("FIRST_REQUEST")) }
      let text = calls == 1 ? "Why did it change?" : "Look for the contrast."
      return ["choices": [["message": ["content": text]]]]
    })
    func send(_ question: String) async throws {
      a.input = question
      a.send(s, client: client)
      for _ in 0..<150 where !a.status.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
      XCTAssertTrue(a.status.isEmpty)
      XCTAssertTrue(a.failure.isEmpty, a.failure)
      XCTAssertNil(a.context)
      XCTAssertNil(a.quotedReplyID)
      XCTAssertFalse(a.shareReviews)
    }
    try await send("FIRST_REQUEST")
    let question = try XCTUnwrap(a.availableReply(in: s.data))
    a.endAsk(presentation, in: s.data.askID)
    let another = a.beginAsk(other, in: s.data)
    XCTAssertTrue(a.visibleMessages(s.data).isEmpty)
    a.attachPassage(in: s.data, including: question.id)
    XCTAssertNil(a.quotedReplyID)
    a.endAsk(another, in: s.data.askID)
    let resumed = a.beginAsk(item, in: s.data)
    XCTAssertNil(a.context)
    a.attachPassage(in: s.data, including: question.id)
    XCTAssertEqual(a.quotedReplyID, question.id)
    try await send("The conditions changed.")
    try await send("What is a contrast?")
    XCTAssertNil(a.availableReply(in: s.data))
    a.attachPassage(in: s.data)
    a.shareReviews = true
    try await send("Can any review words help?")
    XCTAssertNil(a.availableReply(in: s.data))
    XCTAssertEqual(calls, 4)
    XCTAssertEqual(a.visibleMessages(s.data).count, 8)
    XCTAssertTrue(s.data.messages.allSatisfy { $0.passageID == item.id && $0.localOnly == true })
    XCTAssertTrue(StudyTools.conversation(s.data.messages).isEmpty)
    a.endAsk(resumed, in: s.data.askID)
    let synced = try DriveFolder.decode(DriveFolder.payload(s.data))
    XCTAssertTrue(synced.messages.isEmpty)
    XCTAssertNil(synced.askHistory)
    let reopened = Store(file: s.file)
    await reopened.start()
    XCTAssertEqual(reopened.data.messages.last?.passageID, item.id)
    _ = reopened.agent.beginAsk(item, in: reopened.data)
    XCTAssertNil(reopened.agent.context)
    XCTAssertNil(reopened.agent.availableReply(in: reopened.data))
  }
}
