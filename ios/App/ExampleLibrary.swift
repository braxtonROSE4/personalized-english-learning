import Foundation

// Sentences and study notes from the shared example library. The server keeps one
// reviewed set for each meaning, interest and level, so the next learner with the same
// interest gets them with no model call. The phone sends the word, the interest text and
// the level. It never sends the learner profile, notes or answers. A card's definition
// and its sentences are sent only when the learner asked for examples or a study note.
actor ExampleLibrary {
  static let shared = ExampleLibrary()
  static let credential = "ExampleLibrary"
  static let origin = "https://english-example-library.pages.dev"
  static var configured: Bool { wellFormed(Vault.get(credential)) }
  static func wellFormed(_ token: String) -> Bool {
    token.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil
  }
  // A sentence's translation may be kept for everyone only when the sentence is printed on a
  // built-in card. The sentence the learner is reading can come from their own material.
  static func shareable(_ item: Material, reading sentence: String, builtInCard: Bool) -> Bool {
    guard builtInCard else { return false }
    return sentence.clean.isEmpty || cardLines(item, builtInCard: true).contains(sentence.clean)
  }
  // The sentences printed on a built-in card. Empty for a card the learner wrote or changed.
  static func cardLines(_ item: Material, builtInCard: Bool) -> Set<String> {
    guard builtInCard else { return [] }
    return Set(
      ((item.example ?? "").components(separatedBy: "\n") + [item.reply ?? ""]).map(\.clean)
        .filter { !$0.isEmpty })
  }
  // A Mac the learner paired can place the token in the app's own folder, so it does not have
  // to be typed on the phone. It is moved into the Keychain and the file is removed.
  static let delivery = URL.applicationSupportDirectory.appendingPathComponent("ExampleLibrary.token")
  @discardableResult static func adopt(from file: URL = delivery, save: (String) throws -> Void = {
    try Vault.put(credential, $0)
  }) -> Bool {
    guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
    let token = text.clean
    var saved = false
    if wellFormed(token) { saved = (try? save(token)) != nil }
    // Keep the file only when the Keychain refused a good token, so the next launch tries again.
    if saved || !wellFormed(token) { try? FileManager.default.removeItem(at: file) }
    return saved
  }

  struct Reply: Decodable {
    struct Example: Decodable { let en: String }
    struct Related: Decodable { let term, zh, en: String }
    struct Sense: Decodable {
      let rank: Int
      let examples: [Example]
      let related: [Related]
    }
    struct Word: Decodable { let senses: [Sense] }
    let words: [Word]
  }

  typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)
  private let transport: Transport?
  // A meaning nobody asked for yet is written on the server first, which takes about 15 seconds.
  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 40
    config.timeoutIntervalForResource = 45
    return URLSession(configuration: config)
  }()
  init(transport: Transport? = nil) { self.transport = transport }

  struct Note: Decodable {
    struct Line: Decodable { let en, zh: String }
    struct Original: Decodable { let sentence, translation: String }
    let usage: String
    let caution: String?
    let comparisons: [Reply.Related]
    let examples: [Line]
    let originals: [Original]?
  }

  // `custom` marks the learner's own card. The server then follows the card's definition even
  // when the word is in its own table, and keeps nothing.
  static func request(_ item: Material, interest: String, level: String, withMeaning: Bool,
    custom: Bool = false, token: String) throws -> URLRequest {
    var word: [String: Any] = ["word": String(item.title.clean.prefix(80))]
    if withMeaning {
      word["zh"] = String(item.body.clean.prefix(240))
      word["en"] = String((item.hint ?? "").clean.prefix(240))
      if custom { word["custom"] = true }
    }
    return try post("/v1/examples", [
      "interest": String(interest.clean.prefix(100)), "level": level, "fill": 3, "words": [word],
    ], token: token)
  }

  // `lines` are the sentence the learner is reading and the first examples on the page. The
  // server keeps their translations only when `builtIn` is true; see `shareable`.
  static func noteRequest(_ item: Material, lines: [String], level: String, builtIn: Bool,
    custom: Bool = false, token: String) throws -> URLRequest {
    try post("/v1/lesson", [
      "word": String(item.title.clean.prefix(80)), "zh": String(item.body.clean.prefix(240)),
      "en": String((item.hint ?? "").clean.prefix(240)), "level": level, "share": builtIn && !custom,
      "custom": custom,
      "lines": Array(lines.map(\.clean).filter { (1...360).contains($0.count) }.prefix(3)),
    ], token: token)
  }

  // Dictionary senses and example sentences shown on a word's page. `shareable` holds the keys
  // of the units whose translation may be kept for everyone.
  static func translationRequest(_ units: [EntrySource], shareable: Set<String>, token: String)
    throws -> URLRequest {
    try post("/v1/translate", [
      "units": units.map { unit -> [String: Any] in
        [
          "word": String(unit.word.prefix(80)), "kind": unit.kind, "text": unit.text, "part": unit.part,
          "context": unit.context, "share": shareable.contains(unit.key),
        ]
      }
    ], token: token)
  }
  static func translations(_ data: Data, for units: [EntrySource]) -> [String: String] {
    struct Reply: Decodable {
      struct Row: Decodable { let i: Int; let zh: String }
      let translations: [Row]
    }
    guard data.count <= 400_000, let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return [:] }
    var result = [String: String]()
    for row in reply.translations where units.indices.contains(row.i) && EntryBatch.valid(row.zh) {
      result[units[row.i].key] = row.zh.clean
    }
    return result
  }
  func translations(_ units: [EntrySource], shareable: Set<String>) async throws -> [String: String] {
    let token = Vault.get(Self.credential)
    guard transport != nil || Self.wellFormed(token) else { return [:] }
    // The server takes 14 units and text up to 600 characters. Longer ones stay with the caller.
    let fit = units.filter { $0.text.count <= 600 && $0.context.count <= 4 && $0.context.allSatisfy { $0.count <= 300 } }
    guard !fit.isEmpty, fit.count <= 14 else { return [:] }
    let (data, status) = try await send(
      Self.translationRequest(
        fit, shareable: shareable, token: transport == nil ? token : String(repeating: "0", count: 64)))
    guard status == 200 else { throw Tutor.invalid }
    return Self.translations(data, for: fit)
  }

  private static func post(_ path: String, _ body: [String: Any], token: String) throws -> URLRequest {
    guard let url = URL(string: origin + path), wellFormed(token) else { throw Tutor.invalid }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    return request
  }

  // Takes sentences for the most common meaning first. Returns nil when the library
  // cannot fill the request, so the caller can use another source.
  static func variation(_ data: Data, for item: Material, count: Int, excluding: [String])
    -> WordVariation? {
    guard data.count <= 400_000, (1...3).contains(count),
      let reply = try? JSONDecoder().decode(Reply.self, from: data), let word = reply.words.first
    else { return nil }
    var seen = Set(excluding.map(DailyExamples.identity))
    seen.insert(DailyExamples.identity(item.firstExample))
    var lines = [String]()
    var related = [RelatedExpression]()
    for sense in word.senses.sorted(by: { $0.rank < $1.rank }) where lines.count < count {
      let before = lines.count
      for example in sense.examples where lines.count < count {
        let text = example.en.clean
        guard (8...360).contains(text.count), PhotoBrief.has(text.key, item.title.key),
          seen.insert(DailyExamples.identity(text)).inserted
        else { continue }
        lines.append(text)
      }
      guard lines.count > before else { continue }
      for row in sense.related {
        let entry = RelatedExpression(term: row.term.clean, meaning: row.zh.clean, sentence: row.en.clean)
        if entry.valid, entry.term.key != item.title.key, related.count < 4,
          !related.contains(where: { $0.term.key == entry.term.key })
        { related.append(entry) }
      }
    }
    guard lines.count == count else { return nil }
    return WordVariation(
      sentence: lines[0], related: related, additional: Array(lines.dropFirst()), reviewed: true)
  }

  // Returns nil when the reply cannot fill the page, so the caller can use another source.
  static func lesson(_ data: Data, for item: Material, excluding: [String]) -> SenseLesson? {
    guard data.count <= 400_000, let note = try? JSONDecoder().decode(Note.self, from: data) else { return nil }
    var seen = Set(excluding.map(\.key))
    let examples = note.examples.compactMap { row -> SenseLesson.Example? in
      let line = row.en.clean
      guard (8...240).contains(line.count), (2...240).contains(row.zh.clean.count),
        PhotoBrief.has(line.key, item.title.key), seen.insert(line.key).inserted
      else { return nil }
      return SenseLesson.Example(sentence: line, translation: row.zh.clean)
    }
    guard examples.count >= 3 else { return nil }
    let lesson = SenseLesson(
      originals: (note.originals ?? []).map {
        SenseLesson.Example(sentence: $0.sentence, translation: $0.translation.clean)
      },
      caution: note.caution?.clean, usage: note.usage.clean, examples: Array(examples.prefix(3)),
      comparisons: note.comparisons.prefix(2).map {
        RelatedExpression(term: $0.term.clean, meaning: $0.zh.clean, sentence: $0.en.clean)
      })
    return lesson.valid(for: item, excluding: excluding) ? lesson : nil
  }

  func lesson(_ item: Material, sentence: String, lines: [String], level: String, builtIn: Bool,
    custom: Bool = false) async throws -> SenseLesson? {
    let token = Vault.get(Self.credential)
    guard transport != nil || !token.isEmpty else { return nil }
    let (data, status) = try await send(
      Self.noteRequest(
        item, lines: (sentence.clean.isEmpty ? [] : [sentence]) + lines.prefix(2), level: level,
        builtIn: builtIn, custom: custom, token: transport == nil ? token : String(repeating: "0", count: 64)))
    guard status == 200 else { throw Tutor.invalid }
    return Self.lesson(data, for: item, excluding: lines)
  }

  func variation(_ item: Material, interest: String, level: String, count: Int,
    excluding: [String], withMeaning: Bool, custom: Bool = false) async throws -> WordVariation? {
    let token = Vault.get(Self.credential)
    guard transport != nil || !token.isEmpty else { return nil }
    let (data, status) = try await send(
      Self.request(
        item, interest: interest, level: level, withMeaning: withMeaning, custom: custom,
        token: transport == nil ? token : String(repeating: "0", count: 64)))
    guard status == 200 else { throw Tutor.invalid }
    return Self.variation(data, for: item, count: count, excluding: excluding)
  }

  private func send(_ request: URLRequest) async throws -> (Data, Int) {
    let data: Data
    let status: Int
    if let transport {
      (data, status) = try await transport(request)
    } else {
      let (body, response) = try await session.data(for: request)
      (data, status) = (body, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
    return (data, status)
  }
}
