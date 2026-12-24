import XCTest

@testable import EnglishPractice

extension PracticeTests {
  @MainActor func testProfilePersistenceAndPrivacy() async throws {
    let s = await makeStore()
    let old = try JSONDecoder().decode(
      Plan.self,
      from: Data(
        #"{"daily":9,"total":300,"level":"C1","interest":"Music","goal":"Speak","end":""}"#.utf8))
    XCTAssertNil(old.personal)
    XCTAssertEqual(old.reviewCap, 9)
    var plan = old
    plan.profile[.background] = "Private sample"
    plan.profile[.situations] = "interviews"
    plan.profile[.exam] = "Sample result"
    plan.profile.minutes = 20
    XCTAssertTrue(s.edit { $0.plan = plan })
    XCTAssertEqual(s.availableMinutes, 20)
    XCTAssertTrue(s.setStudyMinutes(5, for: s.today))
    XCTAssertEqual(s.availableMinutes, 5)
    XCTAssertTrue(s.setStudyMinutes(nil, for: s.today))
    XCTAssertEqual(s.availableMinutes, 20)
    let opened = Store(file: s.file)
    await opened.start()
    XCTAssertEqual(opened.data.plan, plan)
    XCTAssertTrue(s.teachingContext.isEmpty)
    XCTAssertTrue(s.edit { $0.plan.profile.online = true })
    XCTAssertEqual(s.teachingContext["background"], "Private sample")
    XCTAssertTrue(s.goalTopics.contains("interviews"))
    let exported = try DriveFolder.decode(DriveFolder.payload(s.data))
    XCTAssertEqual(exported.plan, old)
    XCTAssertNil(exported.studyEvents)
    let previous = s.data.revision
    XCTAssertFalse(s.edit { $0.plan.profile[.language] = String(repeating: "a", count: 501) })
    XCTAssertEqual(s.data.revision, previous)
    XCTAssertEqual(s.data.plan.level, "C1")
    let course = CourseFixtures.yesterday(s.today)
    XCTAssertTrue(s.recordCourse(course))
    XCTAssertEqual(s.data.plan.interest, "Music")
    XCTAssertEqual(s.data.plan.level, "C1")
  }

  @MainActor func testProfileProposalAndUndo() async throws {
    let s = await makeStore()
    XCTAssertTrue(s.edit { $0.plan.interest = "Music" })
    let request = StudyTools(s, "I work in publishing. I enjoy sailing.")
    _ = try await request.stage(
      "suggest_profile", ["background": "publishing", "interest": "sailing"])
    let batch = try XCTUnwrap(request.finish("", true).batch)
    XCTAssertEqual(batch.change?.confirm, true)
    XCTAssertFalse(s.stageResult(batch, fromAgent: false))
    XCTAssertNil(s.data.plan.personal)
    var archive = s.data
    archive.pending = batch
    XCTAssertTrue(s.save(archive))
    XCTAssertTrue(s.apply(batch, fromAgent: true))
    XCTAssertEqual(s.data.plan.interest, "Music, sailing")
    XCTAssertEqual(s.data.plan.profile[.background], "publishing")
    s.undo()
    XCTAssertNil(s.data.plan.personal)
    XCTAssertEqual(s.data.plan.interest, "Music")
    for input in [
      "Tomorrow I will give a talk", "Translate this", "I am a student", "Don't save my talk",
    ] {
      let tool = StudyTools(s, input)
      do {
        _ = try await tool.stage("suggest_profile", ["background": "talk"])
        XCTFail("Temporary or unsupported data")
      } catch { XCTAssertNil(tool.finish("", true).batch) }
    }
    let follow = StudyTools(s, "Switch to chess")
    _ = try await follow.stage("follow_topic", ["topic": "chess"])
    XCTAssertTrue(follow.op.confirm)
    XCTAssertTrue(s.edit { $0.plan.goal = "A new goal" })
    XCTAssertFalse(s.stageResult(try XCTUnwrap(follow.finish("", true).batch), fromAgent: false))
  }

  @MainActor func testProfileEvidenceAndCorrections() async throws {
    let s = await makeStore()
    var a = s.data
    let m = try XCTUnwrap(s.newCards.first?.item)
    a.attempts = [
      Attempt(item: m.id, day: Day.add(s.today, -2), mode: .meaning, rating: 3, title: m.title),
      Attempt(
        item: m.id, day: s.today, mode: .dictation, rating: 1, title: m.title, correct: false),
      Attempt(item: m.id, day: s.today, mode: .dictation, rating: 3, title: m.title, correct: true),
    ]
    var course = CourseFixtures.yesterday(s.today)
    course.evidence = []
    for mode in [Delivery.typed, .voice, .corrected, .voice, .voice, .reading, .listening] {
      var e = Evidence(
        lesson: UUID(), date: s.today, at: Date(), kind: .first, mode: mode,
        hint: mode == .voice ? 1 : 0, question: "Reason?", answer: "A reason", phrase: "reason")
      e.correct = true
      course.evidence.append(e)
    }
    var disputed = course.evidence[0]
    disputed.dispute = true
    course.evidence.append(disputed)
    a.course = course
    XCTAssertTrue(s.save(a))
    let r = s.profileReport
    XCTAssertEqual(r[.reading].fraction, "1/1")
    XCTAssertEqual(r[.listening].fraction, "2/2")
    XCTAssertEqual(r[.writing].fraction, "1/1")
    XCTAssertEqual(r[.speaking].fraction, "0/3")
    XCTAssertEqual(r.edited, 1)
    XCTAssertEqual(r.methods[.meaning]?.fraction, "0/1")
    XCTAssertEqual(r.focus(s.data.plan.profile), [.speaking])
    XCTAssertTrue(s.edit { $0.plan.profile.corrections["speaking"] = "Practise interviews" })
    XCTAssertTrue(s.profileReport.focus(s.data.plan.profile).isEmpty)
    XCTAssertTrue(
      s.edit {
        $0.plan.profile.corrections.removeAll()
        $0.plan.profile.hidden.insert("speaking")
      })
    XCTAssertTrue(s.profileReport.focus(s.data.plan.profile).isEmpty)
    XCTAssertEqual(s.profileReport[.speaking].fraction, "0/3")
    s.today = Day.add(s.today, 29)
    XCTAssertEqual(s.profileReport[.speaking].total, 0)
  }

  @MainActor func testProfileRequestScope() async throws {
    let s = await makeStore()
    XCTAssertTrue(
      s.edit {
        $0.plan.profile[.background] = "Private sample"
        $0.plan.profile.online = true
      })
    let article = try XCTUnwrap(s.pick(.reading))
    for passage in [false, true] {
      let tool = StudyTools(
        s, "What is the main idea?", reference: passage ? article : nil,
        client: Client(call: { _, body in
          let text = try Harness.json(body)
          XCTAssertEqual(text.contains("Private sample"), !passage)
          XCTAssertEqual(text.contains("suggest_profile"), !passage)
          return ["choices": [["message": ["content": "An example."]]]]
        }))
      _ = try await tool.run()
    }
  }

  @MainActor func testProfileHabitAndTopics() async throws {
    let s = await makeStore()
    let words = (1...3).map {
      Material(kind: .word, title: "Sample \($0)", body: "Meaning", topic: "Cycling")
    }
    var a = s.data
    a.materials = words
    a.saved = Set(words.map(\.id))
    let noon = try XCTUnwrap(Day.date(s.today)).addingTimeInterval(12 * 3600)
    a.studyEvents = [0, 30, 60, 500, 550].map { noon.addingTimeInterval(Double($0)) }
    XCTAssertTrue(s.save(a, library: true))
    XCTAssertEqual(s.profileReport.sessions, [60, 50])
    XCTAssertEqual(s.profileReport.topics["Cycling"], 3)
    XCTAssertTrue(s.data.plan.interest.isEmpty)
    XCTAssertTrue(s.edit { $0.plan.profile.hidden.insert("topic.cycling") })
    XCTAssertNil(s.profileReport.topics["Cycling"])
    XCTAssertTrue(s.data.plan.interest.isEmpty)
    XCTAssertNil(try DriveFolder.decode(DriveFolder.payload(s.data)).studyEvents)
    let item = words[0]
    XCTAssertNotEqual(
      WordNotes.cacheURL(item, "Example"), WordNotes.cacheURL(item, "Example", profile: "one"))
    XCTAssertEqual(["x": "a", "y": "b"].profileCacheKey, ["y": "b", "x": "a"].profileCacheKey)
  }
}
