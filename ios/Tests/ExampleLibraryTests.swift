import XCTest

@testable import EnglishPractice

final class ExampleLibraryTests: XCTestCase {
  private let item = Material(
    kind: .word, title: "podium", body: "领奖台", hint: "where the top three stand",
    example: "He reached the podium.")

  private func reply(_ senses: [[String: Any]]) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["words": [["word": "podium", "status": "ready", "senses": senses]]])
  }
  private func sense(_ rank: Int, _ lines: [String], related: [[String: String]] = []) -> [String: Any] {
    ["rank": rank, "examples": lines.map { ["en": $0, "zh": "译文", "general": false] }, "related": related]
  }

  func testLibraryReplyBecomesReviewedVariation() throws {
    let data = try reply([
      sense(2, ["A second meaning of podium appears in this longer line."]),
      sense(1, [
        "He reached the podium.", "The rookie kept calm and claimed a podium in the rain.",
        "This line never uses the headword at all.", "A clean stop secured a podium for the team.",
        "Fans cheered below the podium after the ceremony.", "Nobody expected a podium from that grid slot.",
      ], related: [
        ["term": "top three", "zh": "前三名", "en": "She finished in the top three again."],
        ["term": "podium", "zh": "重复原词", "en": "The podium was crowded."],
        ["term": "broken", "zh": "句子里没有这个表达", "en": "This sentence lacks the term."],
      ]),
    ])
    let existing = ["A clean stop secured a podium for the team."]
    let batch = try XCTUnwrap(ExampleLibrary.variation(data, for: item, count: 3, excluding: existing))
    XCTAssertEqual(batch.sentences, [
      "The rookie kept calm and claimed a podium in the rain.",
      "Fans cheered below the podium after the ceremony.", "Nobody expected a podium from that grid slot.",
    ])
    XCTAssertEqual(batch.related.map(\.term), ["top three"])
    XCTAssertEqual(batch.related.first?.meaning, "前三名")
    // The server reviewed the topic, so the phone does not ask for a literal F1 token again.
    XCTAssertTrue(batch.matches(item, topic: "F1", count: 3, excluding: existing))
    var local = batch
    local.reviewed = nil
    XCTAssertFalse(local.matches(item, topic: "F1", count: 3, excluding: existing))
    let saved = try JSONDecoder().decode(WordVariation.self, from: JSONEncoder().encode(batch))
    XCTAssertEqual(saved.reviewed, true)
    let old = try JSONDecoder().decode(WordVariation.self, from: Data(#"{"sentence":"A podium.","related":[]}"#.utf8))
    XCTAssertNil(old.reviewed)
  }

  func testLibraryReplyShortOfSentencesIsNotUsed() throws {
    let data = try reply([sense(1, ["Only one podium sentence is available here.", "He reached the podium."])])
    XCTAssertNil(ExampleLibrary.variation(data, for: item, count: 3, excluding: []))
    XCTAssertNotNil(ExampleLibrary.variation(data, for: item, count: 1, excluding: []))
    XCTAssertNil(ExampleLibrary.variation(Data("not json".utf8), for: item, count: 1, excluding: []))
    let pending = try JSONSerialization.data(withJSONObject: ["words": [["word": "podium", "status": "pending", "senses": []]]])
    XCTAssertNil(ExampleLibrary.variation(pending, for: item, count: 1, excluding: []))
  }

  func testLibrarySharesOnlyCardSentences() {
    var card = Material(kind: .word, title: "podium", body: "领奖台", example: "He reached the podium.\nShe left the podium.")
    card.reply = "Was that a podium finish?"
    XCTAssertTrue(ExampleLibrary.shareable(card, reading: "", builtInCard: true))
    XCTAssertTrue(ExampleLibrary.shareable(card, reading: " She left the podium. ", builtInCard: true))
    XCTAssertTrue(ExampleLibrary.shareable(card, reading: "Was that a podium finish?", builtInCard: true))
    // A sentence from the learner's own reading, and anything on a card the learner wrote.
    XCTAssertFalse(ExampleLibrary.shareable(card, reading: "My boss stood on the podium at our offsite.", builtInCard: true))
    XCTAssertFalse(ExampleLibrary.shareable(card, reading: "", builtInCard: false))
    XCTAssertTrue(ExampleLibrary.wellFormed(String(repeating: "a", count: 64)))
    XCTAssertFalse(ExampleLibrary.wellFormed("sk-" + String(repeating: "a", count: 61)))
    XCTAssertFalse(ExampleLibrary.wellFormed(String(repeating: "A", count: 64)))
  }

  func testLibraryRequestSendsMeaningOnlyWhenAsked() throws {
    let token = String(repeating: "a", count: 64)
    let plain = try ExampleLibrary.request(item, interest: " F1 ", level: "B1", withMeaning: false, token: token)
    XCTAssertEqual(plain.url?.absoluteString, "https://english-example-library.pages.dev/v1/examples")
    XCTAssertEqual(plain.value(forHTTPHeaderField: "Authorization"), "Bearer " + token)
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(plain.httpBody)) as? [String: Any])
    XCTAssertEqual(Set(body.keys), ["interest", "level", "fill", "words"])
    XCTAssertEqual(body["interest"] as? String, "F1")
    XCTAssertEqual(body["words"] as? [[String: String]], [["word": "podium"]])
    let own = try ExampleLibrary.request(item, interest: "F1", level: "B1", withMeaning: true, custom: true, token: token)
    let marked = try XCTUnwrap(
      (JSONSerialization.jsonObject(with: XCTUnwrap(own.httpBody)) as? [String: Any])?["words"] as? [[String: Any]])
    XCTAssertEqual(marked.first?["custom"] as? Bool, true)
    let asked = try ExampleLibrary.request(item, interest: "F1", level: "B1", withMeaning: true, token: token)
    let words = try XCTUnwrap(
      (JSONSerialization.jsonObject(with: XCTUnwrap(asked.httpBody)) as? [String: Any])?["words"] as? [[String: String]])
    XCTAssertEqual(words, [["word": "podium", "zh": "领奖台", "en": "where the top three stand"]])
    XCTAssertThrowsError(try ExampleLibrary.request(item, interest: "F1", level: "B1", withMeaning: false, token: "short"))
  }

  func testLibraryStudyNoteBecomesLesson() async throws {
    let note: [String: Any] = [
      "status": "ready", "usage": "指比赛中前三名选手站上的领奖台，也可以指登上领奖台的成绩。",
      "caution": "不要和 stage 混用。",
      "comparisons": [
        ["term": "stage", "zh": "stage 是表演用的舞台。", "en": "The band walked onto the stage at nine."],
        ["term": "platform", "zh": "platform 多指站台或讲台。", "en": "She waited on the platform for the train."],
      ],
      "examples": [
        ["en": "He reached the podium.", "zh": "和词卡例句重复"],
        ["en": "She stood on the podium for the first time.", "zh": "她第一次站上领奖台。"],
        ["en": "This line has no headword in it.", "zh": "没有原词"],
        ["en": "A podium was set up near the finish line.", "zh": "终点线附近搭了一个领奖台。"],
        ["en": "They missed the podium by one second.", "zh": "他们以一秒之差无缘领奖台。"],
      ],
      "originals": [["sentence": "He reached the podium.", "translation": "他登上了领奖台。"]],
    ]
    let data = try JSONSerialization.data(withJSONObject: note)
    let lesson = try XCTUnwrap(ExampleLibrary.lesson(data, for: item, excluding: ["He reached the podium."]))
    XCTAssertEqual(lesson.examples.map(\.sentence), [
      "She stood on the podium for the first time.", "A podium was set up near the finish line.",
      "They missed the podium by one second.",
    ])
    XCTAssertEqual(lesson.comparisons.map(\.term), ["stage", "platform"])
    XCTAssertEqual(lesson.originals?.first?.translation, "他登上了领奖台。")
    var short = note
    short["examples"] = Array((note["examples"] as! [[String: String]]).prefix(3))
    XCTAssertNil(ExampleLibrary.lesson(try JSONSerialization.data(withJSONObject: short), for: item, excluding: []))
    XCTAssertNil(ExampleLibrary.lesson(Data(#"{"status":"unknown"}"#.utf8), for: item, excluding: []))

    let token = String(repeating: "a", count: 64)
    let request = try ExampleLibrary.noteRequest(
      item, lines: ["I read about a podium.", "He reached the podium.", "Two.", "Three."], level: "B1",
      builtIn: false, token: token)
    XCTAssertEqual(request.url?.path, "/v1/lesson")
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    XCTAssertEqual(Set(body.keys), ["word", "zh", "en", "level", "share", "custom", "lines"])
    XCTAssertEqual(body["custom"] as? Bool, false)
    XCTAssertEqual(body["share"] as? Bool, false)
    XCTAssertEqual((body["lines"] as? [String])?.count, 3)
    let library = ExampleLibrary { _ in (data, 200) }
    let served = try await library.lesson(item, sentence: "", lines: ["He reached the podium."], level: "B1", builtIn: true)
    XCTAssertEqual(served?.usage, lesson.usage)
  }

  func testLibraryTransportFailureIsReported() async throws {
    let data = try reply([sense(1, ["Fans cheered below the podium after the ceremony."])])
    let ready = ExampleLibrary { _ in (data, 200) }
    let batch = try await ready.variation(item, interest: "F1", level: "B1", count: 1, excluding: [], withMeaning: false)
    XCTAssertEqual(batch?.sentence, "Fans cheered below the podium after the ceremony.")
    let down = ExampleLibrary { _ in (Data(), 503) }
    do {
      _ = try await down.variation(item, interest: "F1", level: "B1", count: 1, excluding: [], withMeaning: false)
      XCTFail("A failed request must not look like an empty library")
    } catch is Problem {}
  }
}
