import CryptoKit
import SQLite3
import SwiftUI

struct WordSense {
  let pos: String, gloss: String, samples: [String]
  var translations: [String]
  init?(_ value: Any) {
    guard let row = value as? [Any], row.count >= 3, let part = row[0] as? String,
      let meaning = row[2] as? String, !meaning.clean.isEmpty
    else { return nil }
    pos = part
    gloss = meaning
    translations = row[1] as? [String] ?? []
    samples = row.count > 3 ? row[3] as? [String] ?? [] : []
  }
}

struct WordNotes {
  var entry: DictionaryEntry?
  let primary: EntrySource
  var examples: [[String]] = []
  var contextual = 0
  var near: [String: [String]] = [:]
  init(_ item: Material, sentence: String) {
    primary = EntrySource.lesson(item)
    entry = DictionaryEntry.find(item.title)
    let extra = Self.read(entry?.word ?? item.title.key)
    near = extra.0
    var seen = Set<String>()
    func key(_ s: String) -> String { s.key.filter { $0.isLetter || $0.isNumber } }
    var lines = [[sentence, "", sentence == item.firstExample ? item.credit ?? "" : ""]]
    if let source = item.example {
      for line in source.components(separatedBy: "\n")
      where line.contains(where: { $0.isASCII && $0.isLetter }) {
        lines.append([line, "", item.credit ?? ""])
      }
    }
    if let reply = item.reply, reply.localizedCaseInsensitiveContains(item.title) {
      lines.append([reply, "", item.credit ?? ""])
    }
    let originalCount = lines.count
    if item.id == "单词/" + item.title.key, let examples = DailyExamples.course[item.title.key] {
      lines += examples.map { [$0, "", "English Practice"] }
    }
    let references = (entry?.examples ?? []) + extra.1
    // Prefer concise examples and retain each original source alongside the text.
    lines += references.sorted { a, b in
      let lengthA = a.first?.count ?? 0
      let lengthB = b.first?.count ?? 0
      return abs(lengthA - 48) < abs(lengthB - 48)
    }
    for (index, line) in lines.enumerated() {
      guard let first = line.first, !first.clean.isEmpty, seen.insert(key(first)).inserted else {
        continue
      }
      if index < originalCount { contextual += 1 }
      examples.append(line)
      if examples.count == 5 { break }
    }
  }
  // Expand only dictionary markers at the beginning of a Chinese gloss.
  static func phraseGloss(_ raw: String) -> String {
    let text = raw.clean
    let labels = [
      "[体]": "体育", "[经]": "经济", "[医]": "医学", "[法]": "法律", "[计]": "计算机",
      "n.": "名词", "v.": "动词", "a.": "形容词", "adj.": "形容词", "adv.": "副词", "vt.": "及物动词", "vi.": "不及物动词",
    ]
    guard let (prefix, label) = labels.first(where: { text.hasPrefix($0.key) }) else { return text }
    let body = String(text.dropFirst(prefix.count)).clean
    guard let first = body.unicodeScalars.first, (0x4e00...0x9fff).contains(first.value) else {
      return text
    }
    return label + " · " + body
  }

  static func cacheURL(_ item: Material, _ sentence: String, profile: String = "") -> URL {
    let context = [item.title, item.body, item.hint ?? "", sentence].joined(separator: "\n") + (profile.isEmpty ? "" : "\n"+profile)
    let key = SHA256.hash(data: Data(context.utf8)).map { String(format: "%02x", $0) }.joined()
    return URL.cachesDirectory.appendingPathComponent("entry-" + key + ".json")
  }
  static func translation(for line: String, item: Material) -> String {
    if !line.clean.isEmpty, let text = EntryTranslator.saved(EntrySource.lesson(item).sentence(line)) { return text }
    guard !line.clean.isEmpty,
      let data = try? Data(contentsOf: cacheURL(item, item.firstExample)),
      let lesson = try? JSONDecoder().decode(SenseLesson.self, from: data)
    else { return "" }
    return (lesson.originals ?? []).first { $0.sentence.clean == line.clean }?.translation ?? ""
  }
  // Match the exact text, never a position. Selection and dictionary order can change.
  mutating func translate(_ lesson: SenseLesson) {
    for i in examples.indices where examples[i].count > 1 && examples[i][1].clean.isEmpty {
      if let row = lesson.originals?.first(where: { $0.sentence.clean == examples[i][0].clean }),
        (2...240).contains(row.translation.clean.count)
      {
        examples[i][1] = row.translation.clean
      }
    }
  }
  mutating func restoreLesson(for item: Material, sentence: String, profile: String = "") -> SenseLesson? {
    guard let data = try? Data(contentsOf: Self.cacheURL(item, sentence, profile:profile)),
      let lesson = try? JSONDecoder().decode(SenseLesson.self, from: data),
      lesson.valid(for: item, excluding: examples.map { $0[0] })
    else { return nil }
    translate(lesson)
    return lesson
  }
  private static func read(_ word: String) -> ([String: [String]], [[String]]) {
    var db: OpaquePointer?
    var stmt: OpaquePointer?
    defer {
      sqlite3_finalize(stmt)
      sqlite3_close(db)
    }
    guard
      sqlite3_open_v2(Store.resource("word_details.sqlite").path, &db, SQLITE_OPEN_READONLY, nil)
        == SQLITE_OK,
      sqlite3_prepare_v2(db, "SELECT data FROM details WHERE word=?", -1, &stmt, nil) == SQLITE_OK,
      sqlite3_bind_text(stmt, 1, word.key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        == SQLITE_OK,
      sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0),
      let root = try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8))
        as? [Any], root.count == 2
    else { return ([:], []) }
    var related = [String: [String]]()
    for row in root[0] as? [[Any]] ?? [] where row.count == 2 {
      if let gloss = row[0] as? String, let words = row[1] as? [String] { related[gloss] = words }
    }
    return (related, root[1] as? [[String]] ?? [])
  }
}

// A dictionary sense belongs to its gloss, not to its position in a list.
// A sentence is translated independently of whichever lesson is currently open.
struct EntrySource: Codable, Hashable {
  let word: String
  let kind: String
  let text: String
  let part: String
  let context: [String]

  var key: String {
    let data = Data(
      ([word, kind, text, part] + context).map { "\($0.utf8.count):" + $0 }.joined().utf8)
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  static func sense(_ word: String, _ sense: WordSense) -> Self {
    Self(word: word, kind: "sense", text: sense.gloss, part: sense.pos, context: sense.samples)
  }
  static func lesson(_ item: Material) -> Self {
    // A topic can disambiguate the first example (e.g. basketball vs. computing).
    // Other examples in this same entry can illustrate completely different senses.
    let topic = String((item.topic ?? "").prefix(100))
    let meaning = String(item.body.prefix(220))
    return Self(word: item.title, kind: "sentence", text: item.firstExample, part: "",
                context: [topic, meaning])
  }
  func sentence(_ line: String) -> Self {
    if line == text { return self }
    // A paraphrase can change inflection and word order. Give the translator
    // a domain clue only for shared phrasing. Unrelated contexts stay independent.
    func roots(_ value: String) -> Set<String> {
      Set(value.lowercased().split(whereSeparator: { !$0.isLetter })
        .filter { $0.count >= 5 }.map { String($0.prefix(5)) })
    }
    let common = roots(line).intersection(roots(text)).subtracting(roots(word))
    guard common.count >= 2 else { return .example(word, line) }
    return Self(word: word, kind: "sentence", text: line, part: "",
                context: context + [String(text.prefix(240))])
  }
  static func example(_ word: String, _ text: String) -> Self {
    Self(word: word, kind: "sentence", text: text, part: "", context: [])
  }
}

struct EntryBatch: Decodable {
  struct Row: Decodable {
    let id: Int
    let source: String
    let chinese: String
  }
  let translations: [Row]
  static func valid(_ value: String) -> Bool {
    (1...500).contains(value.clean.count)
      && value.unicodeScalars.contains { (0x3400...0x9fff).contains($0.value) }
      && !value.contains("http") && !value.contains("```")
  }
  // A model may echo a non-breaking space as a normal space (e.g. 400 km).
  // Keep cache keys exact and compare only whitespace-normalized echoes.
  static func echo(_ text: String) -> String {
    text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  }
  func checked(_ units: [EntrySource]) -> [String: String]? {
    guard translations.count == units.count else { return nil }
    var result = [String: String]()
    for row in translations {
      guard units.indices.contains(row.id), Self.echo(units[row.id].text) == Self.echo(row.source),
        Self.valid(row.chinese), result[units[row.id].key] == nil
      else { return nil }
      result[units[row.id].key] = row.chinese.clean
    }
    return result
  }
}

extension WordNotes {
  func sentenceSource(_ word: String, _ line: String) -> EntrySource {
    primary.word == word ? primary.sentence(line) : .example(word, line)
  }
  // Units whose Chinese may be kept in the shared library: dictionary senses, dictionary and
  // course examples, and the sentences printed on a built-in card. The first `contextual` rows
  // come from the card or from what the learner is reading, so they need to be in `cardLines`.
  // A later row can borrow the card's topic and meaning as context. On a card the learner
  // wrote or changed, such a row is not shared either.
  func shareable(_ word: String, cardLines: Set<String> = [], builtInCard: Bool = false) -> Set<String> {
    var keys = Set((entry?.definitions ?? []).map { EntrySource.sense(word, $0).key })
    for (index, row) in examples.enumerated() {
      guard let line = row.first else { continue }
      let unit = sentenceSource(word, line)
      if index < contextual ? cardLines.contains(line.clean) : builtInCard || unit.context.isEmpty {
        keys.insert(unit.key)
      }
    }
    return keys
  }
  func missingTranslations(_ word: String) -> [EntrySource] {
    var units = (entry?.definitions ?? []).compactMap { sense -> EntrySource? in
      guard !sense.translations.contains(where: EntryBatch.valid) else { return nil }
      return .sense(word, sense)
    }
    for row in examples where row.count > 1 && !EntryBatch.valid(row[1]) {
      units.append(sentenceSource(word, row[0]))
    }
    var seen = Set<EntrySource>()
    return units.filter { seen.insert($0).inserted }
  }

  mutating func applyTranslations(_ values: [String: String], word: String) {
    for i in examples.indices
    where examples[i].count > 1 && !EntryBatch.valid(examples[i][1]) {
      if let text = values[sentenceSource(word, examples[i][0]).key] { examples[i][1] = text }
    }
    if var dictionary = entry {
      for i in dictionary.definitions.indices {
        let sense = dictionary.definitions[i]
        if !sense.translations.contains(where: EntryBatch.valid),
          let text = values[EntrySource.sense(word, sense).key]
        {
          dictionary.definitions[i].translations = [text]
        }
      }
      entry = dictionary
    }
  }
}

actor EntryTranslator {
  static let shared = EntryTranslator()
  static let base = URL.applicationSupportDirectory.appendingPathComponent("EntryChinese-v1", isDirectory: true)
  private struct Revision: Decodable {
    let word: String, source: String, key: String, zh: String
  }
  private static let revisions: [String:Revision] = {
    let rows: [Revision] = Editions.read("entry-revisions")
    return Dictionary(rows.map { ($0.key, $0) }, uniquingKeysWith: { _, last in last })
  }()
  static func saved(_ unit: EntrySource, in directory: URL = base) -> String? {
    if let edit = revisions[unit.key], edit.source == unit.text, edit.word == unit.word,
       EntryBatch.valid(edit.zh) { return edit.zh }
    let file = directory.appendingPathComponent(unit.key + ".txt")
    guard let text = try? String(contentsOf: file, encoding: .utf8), EntryBatch.valid(text) else { return nil }
    return text
  }
  private var pending: [String: Task<[String: String], Error>] = [:]
  private let directory: URL
  init(
    directory: URL = EntryTranslator.base
  ) {
    self.directory = directory
  }
  private func url(_ unit: EntrySource) -> URL {
    directory.appendingPathComponent(unit.key + ".txt")
  }
  func cached(_ units: [EntrySource]) -> [String: String] {
    var result = [String: String]()
    for unit in units {
      if let text = Self.saved(unit, in: directory) {
        result[unit.key] = text
      }
    }
    return result
  }
  func fill(_ batch: [EntrySource], tutor: Tutor, shareable: Set<String> = []) async throws -> [String: String] {
    let known = cached(batch)
    let missing = batch.filter { known[$0.key] == nil }
    var waiting = [(String,Task<[String: String], Error>)]()
    let units = missing.filter { unit in
      if let job = pending[unit.key] {
        waiting.append((unit.key, job))
        return false
      }
      return true
    }
    var result = known
    if !units.isEmpty {
      let job = start(units, tutor: tutor, shareable: shareable)
      for unit in units { pending[unit.key] = job }
      defer { for unit in units { pending[unit.key] = nil } }
      result.merge(try await job.value) { a, _ in a }
    }
    for (key, job) in waiting { result[key] = try await job.value[key] }
    return result
  }
  enum Failure: Error { case invalidRows }
  private func start(_ all: [EntrySource], tutor: Tutor, shareable: Set<String>) -> Task<[String: String], Error> {
    Task<[String: String], Error> {
      // The shared library answers first. The learner's own key translates what it could not.
      var found = [String: String]()
      if ExampleLibrary.configured {
        found = (try? await ExampleLibrary.shared.translations(all, shareable: shareable)) ?? [:]
        if !found.isEmpty {
          try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
          for unit in all {
            if let value = found[unit.key] {
              try Data(value.utf8).write(to: url(unit), options: [.atomic, .completeFileProtection])
            }
          }
        }
      }
      let units = all.filter { found[$0.key] == nil }
      guard !units.isEmpty else { return found }
      let input: [JSON] = units.enumerated().map { i, u in
        [
          "id": i, "word": u.word, "kind": u.kind, "source": EntryBatch.echo(u.text), "part": u.part,
          (u.kind == "sense" ? "examples" : "lessonTopicAndMeaning"): u.context,
        ]
      }
      let reply: EntryBatch = try await tutor.ask(
        "Contextual Chinese dictionary translations",
        """
        Translate each entry independently into natural Simplified Chinese. Do not apply one meaning to all rows.
        For kind sense, identify the precise meaning of word using the English gloss, part of speech and examples.
        Give a concise, idiomatic Chinese dictionary equivalent for THAT sense, adding a brief qualifier if ambiguous.
        For a sentence with lessonTopicAndMeaning=[topic,meaning,optional related English example], resolve domain-specific meanings and idioms using THIS lesson, including sports tactics and software. Only use the provided hints when consistent with the sentence. If hints are empty, infer from this sentence alone. Do not invert comparisons, quantities or negations, even if the sentence seems surprising.
        Translate the WHOLE sentence naturally, preserving names, negatives, numbers and tone. Respect idioms, humor, slang, technical terms and pronoun references. Translate the meaning, not a word-for-word gloss. Use natural spoken Chinese for dialogue. Never default to a software meaning.
        Never import context from another row, even for the same headword. For a sense give the actual equivalent, not a translation of an example. Avoid stiff literal definitions.
        Return {"translations":[{"id":0,"source":"exact unchanged source","chinese":"..."}]}.
        One row per input with its original id and exact source. No commentary or added labels.
        """, ["entries": input], validationFailure: Failure.invalidRows
      ) { (batch: EntryBatch) in batch.checked(units) != nil }
      guard let values = reply.checked(units) else { throw Tutor.invalid }
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      for unit in units {
        if let value = values[unit.key] {
          try Data(value.utf8).write(to: url(unit), options: [.atomic, .completeFileProtection])
        }
      }
      return values.merging(found) { mine, _ in mine }
    }
  }
}


// All examples, including the sentences shown before the full entry is opened.
extension WordNotes {
  func translationSources(_ word: String) -> [EntrySource] {
    let lines = examples.compactMap { row -> EntrySource? in
      guard let line = row.first, !line.clean.isEmpty else { return nil }
      return sentenceSource(word, line)
    }
    return lines + (entry?.definitions ?? []).map { .sense(word, $0) }
  }

  func availableTranslations() -> [String] {
    examples.map { $0.count > 1 ? $0[1] : "" }
      + (entry?.definitions ?? []).map { $0.translations.filter(EntryBatch.valid).joined(separator: "、") }
  }
}

struct EntryPreparation {
  struct Page {
    let day: String
    let word: String
    let sources: [EntrySource]
    let existing: [String]
    var shareable: Set<String> = []
    var missing: [EntrySource] {
      zip(sources, existing).compactMap { EntryBatch.valid($1) ? nil : $0 }
    }
  }
  // This work includes multiple SQLite lookups per word. Never perform it on the main actor.
  // `builtIn` holds the ids of the cards that are unchanged built-in cards.
  static func pages(_ slots: [PhotoSlot], captions: [String:String] = [:], builtIn: Set<String> = []) async throws -> [Page] {
    var pages = [Page]()
    for slot in slots {
      try Task.checkCancellation()
      let item = slot.item
      let line = captions[item.id] ?? item.firstExample
      var notes = WordNotes(item, sentence: line)
      _ = notes.restoreLesson(for: item, sentence: line)
      let lines = ExampleLibrary.cardLines(item, builtInCard: builtIn.contains(item.id))
      pages.append(Page(day: slot.day, word: item.title, sources: notes.translationSources(item.title),
                        existing: notes.availableTranslations(),
                        shareable: notes.shareable(
                          item.title, cardLines: lines, builtInCard: builtIn.contains(item.id))))
    }
    return pages
  }

  // Only split rejected content. Transport, credential and quota failures never fan out.
  private static func translate(_ batch: [EntrySource], service: EntryTranslator, tutor: Tutor,
                                shareable: Set<String>) async throws {
    try Task.checkCancellation()
    do {
      _ = try await service.fill(batch, tutor: tutor, shareable: shareable)
    } catch EntryTranslator.Failure.invalidRows where batch.count > 1 {
      for start in stride(from: 0, to: batch.count, by: 4) {
        try Task.checkCancellation()
        _ = try await service.fill(Array(batch.dropFirst(start).prefix(4)), tutor: tutor, shareable: shareable)
      }
    }
  }

  static func run(_ pages: [Page], tutor: Tutor, service: EntryTranslator = .shared,
                  workers: Int = 4) async throws -> Int {
    var seen = Set<EntrySource>()
    let unique = pages.flatMap(\.missing).filter { seen.insert($0).inserted }
    let shareable = pages.reduce(into: Set<String>()) { $0.formUnion($1.shareable) }
    let existing = await service.cached(unique)
    let needed = unique.filter { existing[$0.key] == nil }
    #if DEBUG
    if ProcessInfo.processInfo.arguments.contains("-entry-cache-only") { return needed.count }
    #endif
    let size = 14
    var cursor = 0
    var failures = 0
    await withTaskGroup(of: Int.self) { group in
      var pending = 0
      while !Task.isCancelled && (cursor < needed.count || pending > 0) {
        while cursor < needed.count && pending < workers && failures < 4 {
          let batch = Array(needed[cursor..<min(cursor + size, needed.count)])
          cursor += batch.count
          pending += 1
          group.addTask {
            do {
              try Task.checkCancellation()
              try await translate(batch, service: service, tutor: tutor, shareable: shareable)
              return 0
            } catch { return 1 }
          }
        }
        guard let failed = await group.next() else { break }
        pending -= 1
        failures = failed == 0 ? 0 : failures + 1
      }
    }
    try Task.checkCancellation()
    let done = await service.cached(needed)
    return needed.count - done.count
  }
}

extension AnyTransition {
  static func studyReveal(reduceMotion: Bool) -> AnyTransition {
    let appear: AnyTransition = reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10))
    return .asymmetric(
      insertion: appear.animation(.smooth(duration: reduceMotion ? 0.12 : 0.28).delay(0.09)),
      removal: .opacity.animation(.easeOut(duration: 0.10)))
  }
}

extension View {
  func studyPaper(_ color: Color = .sheet) -> some View {
    frame(maxWidth: .infinity, alignment: .leading)
      .padding(WordField.inset)
      .background(color, in: RoundedRectangle(cornerRadius: WordField.radius, style: .continuous))
  }
}

enum WordField {
  static let muted = Color.adaptive(0x586673, 0xb5c4d1)
  static let radius: CGFloat = 26
  static let inset: CGFloat = 18
  static func inset(_ compact: Bool) -> CGFloat { compact ? 14 : inset }
  static let blue = Color.adaptive(0x1b648e, 0x98d6ff)
  static let wash = Color.adaptive(0xe3f1fc, 0x213a4f)
}

struct EntrySound: View {
  let line: String
  var head = false
  @EnvironmentObject private var audio: Speaker
  var body: some View {
    Button {
      if audio.playing { audio.stop() } else { audio.play(line) }
    } label: {
      Image(systemName: "speaker.wave.2").font(.system(size: head ? 17 : 15, weight: .medium))
        .foregroundStyle(head ? WordField.blue : WordField.muted)
        .frame(width: 44, height: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(tr("Listen", "听发音") + " · " + line)
  }
}

private struct EntryHeading: View {
  let item: Material
  let entry: DictionaryEntry?
  let compact: Bool
  let close: (() -> Void)?
  let open: (() -> Void)?

  private var meaning: (part: String, text: String) {
    let terms = [
      "n": tr("n.", "名词"), "v": tr("v.", "动词"), "adj": tr("adj.", "形容词"),
      "adv": tr("adv.", "副词"), "vt": tr("vt.", "及物动词"), "vi": tr("vi.", "不及物动词"),
    ]
    let text = item.body.clean
    if let point = text.firstIndex(of: "."), let label = terms[String(text[..<point]).key] {
      let gloss = String(text[text.index(after: point)...]).clean
      if !gloss.isEmpty { return (label, gloss) }
    }
    let parts = Set(
      (entry?.definitions ?? []).map {
        ["s": "adj", "a": "adj", "r": "adv"][$0.pos] ?? $0.pos
      })
    return (parts.count == 1 ? terms[parts.first ?? ""] ?? "" : "", text)
  }
  private var definitionBlock: some View {
    VStack(alignment: .leading, spacing: 5) {
      let gloss = meaning
      let part = Text(gloss.part).font(.subheadline.weight(.medium)).foregroundStyle(Color.sea)
      let link = HStack(spacing: 4) {
        Text(tr("Full entry", "完整词条")).font(.subheadline.weight(.medium))
        Image(systemName: "chevron.right").font(.caption2.bold())
      }.foregroundStyle(Color.sea).fixedSize()
      let definition = Text(gloss.text).font(.system(size: 19, weight: .semibold)).lineSpacing(2)
      // Keep short glosses on one line. Long ones get the entire column.
      if open == nil {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
          if !gloss.part.isEmpty { part.fixedSize() }
          definition.fixedSize(horizontal: false, vertical: true)
        }
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: 9) {
            if !gloss.part.isEmpty { part }
            definition.fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
            link
          }
          VStack(alignment: .leading, spacing: 5) {
            HStack {
              if !gloss.part.isEmpty { part }
              Spacer()
              link
            }
            definition.lineLimit(3)
          }
        }
      }
      if let hint = item.hint, !hint.clean.isEmpty, hint.key != item.body.key {
        let context = Text(hint).font(.subheadline).lineSpacing(2)
          .foregroundStyle(Color.adaptive(0x394f62, 0xc8d9e5))
        if open == nil {
          context.fixedSize(horizontal: false, vertical: true)
        } else if compact {
          ViewThatFits(in: .horizontal) {
            context.fixedSize(horizontal: true, vertical: false)
            Color.clear.frame(height: 0)
          }
        } else {
          context.lineLimit(2)
        }
      }
    }.multilineTextAlignment(.leading).padding(.vertical, compact ? 9 : 11)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
  }

  var body: some View {
    VStack(spacing: 0) {
      if let close {
        VStack(spacing: 0) {
          Text(item.title).font(.system(size: compact ? 28 : 34, weight: .medium, design: .rounded))
            .tracking(-0.55).multilineTextAlignment(.center)
            .minimumScaleFactor(0.45)
            .accessibilityAddTraits(.isHeader).padding(.horizontal, 40)
          HStack(spacing: 0) {
            if let phon = entry?.phon, !phon.isEmpty {
              Text("/" + phon + "/").font(.subheadline).foregroundStyle(Color.sea)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.leading, 10)
            }
            EntrySound(line: item.title, head: true)
          }.padding(.top, -4)
        }.frame(maxWidth: .infinity)
          .overlay(alignment: .topTrailing) {
            Button(action: close) {
              Image(systemName: "xmark").font(.body).foregroundStyle(
                Color.sea
              )
              .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.trailing, -8)
              .accessibilityIdentifier("close-entry")
              .accessibilityLabel(tr("Close", "关闭"))
          }
          .padding(.top, compact ? 7 : 8).padding(.bottom, compact ? 0 : 3)
        Rectangle().fill(Color.sea.opacity(0.16)).frame(height: 1)
      }
      if let open {
        Button(action: open) { definitionBlock }
          .buttonStyle(.plain).accessibilityIdentifier("full-entry")
      } else {
        definitionBlock
      }
    }
    .padding(.horizontal, WordField.inset(compact))
    .background(InkPaper(color: WordField.wash, radius: WordField.radius))
  }
}

struct EntryLine: View {
  let sentence: String
  let word: String
  var translation = ""
  var textSize: CGFloat = 17
  var body: some View {
    HStack(alignment: .center, spacing: 8) {
      VStack(alignment: .leading, spacing: 6) {
        StudyText(sentence, source: word, size: textSize, highlight: word, entryStyle: true)
        if !translation.clean.isEmpty {
          Text(translation).font(.subheadline).lineSpacing(3)
            .foregroundStyle(WordField.muted).fixedSize(horizontal: false, vertical: true)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      EntrySound(line: sentence).padding(.trailing, -9)
    }.fixedSize(horizontal: false, vertical: true)
  }
}

// The headword stays mounted. This view supplies the scrollable material below it.
struct WordAnswer: View {
  static let target = Color.adaptive(0xb23e30, 0xffaa96)
  static let grades = [
    Color.adaptive(0xf9d6ce, 0x5f322d), Color.adaptive(0xffe7ae, 0x584320),
    Color.adaptive(0xc6ead7, 0x214d3c),
  ]
  let item: Material
  let sentence: String
  let compact: Bool
  let active: Bool
  let open: () -> Void
  @State private var notes: WordNotes?
  @State private var translations = true

  @EnvironmentObject private var studyStore: Store
  private var rows: [[String]] {
    guard let notes else { return [] }
    return Array(notes.examples.prefix(notes.contextual > 0 ? min(notes.contextual, 3) : 3))
  }
  private var inset: CGFloat { WordField.inset(compact) }

  private var examplesLabel: some View {
    HStack {
      Text(notes?.contextual == 0 ? tr("Dictionary examples", "词典例句") : tr("Examples", "例句"))
        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
        .accessibilityAddTraits(.isHeader)
      Spacer()
      if rows.contains(where: { $0.count > 1 && !$0[1].clean.isEmpty }) {
        Button {
          translations.toggle()
        } label: {
          HStack(spacing: 5) {
            Image(systemName: translations ? "eye" : "eye.slash")
            Text(tr("Translation", "译文"))
          }.font(.footnote.weight(.medium)).foregroundStyle(Color.sea).frame(minHeight: 44)
        }.buttonStyle(.plain).accessibilityIdentifier("answer-translation")
          .accessibilityValue(translations ? tr("Visible", "显示") : tr("Hidden", "隐藏"))
      }
    }.frame(minHeight: compact ? 36 : 44)
  }
  private func lines(_ count: Int, size: CGFloat = 17) -> some View {
    VStack(spacing: compact ? 12 : 18) {
      ForEach(0..<count, id: \.self) { i in
        let row = rows[i]
        EntryLine(
          sentence: row[0], word: item.title,
          translation: translations && row.count > 1 ? row[1] : "", textSize: size
        )
      }
    }.environment(\.studyAccent, Self.target).fixedSize(horizontal: false, vertical: true)
  }
  private func section(_ title: String, _ text: String, symbol: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(title, systemImage: symbol)
        .font(.subheadline.weight(.semibold)).foregroundStyle(WordField.muted)
        .labelStyle(.titleAndIcon).accessibilityAddTraits(.isHeader)
      Text(text).font(.callout).lineSpacing(4)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, inset)
    .padding(.top, compact ? 12 : 16)
    .padding(.bottom, 2)
    .fixedSize(horizontal: false, vertical: true)
  }
  @ViewBuilder private var supporting: some View {
    let tip = item.tip?.clean ?? ""
    let forms = notes?.entry?.forms.joined(separator: "   ·   ") ?? ""
    if !tip.isEmpty { section(tr("Memory tip", "助记"), tip, symbol: "pencil.line") }
    if !forms.isEmpty { section(tr("Word forms", "词形变化"), forms, symbol: "arrow.triangle.branch") }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      EntryHeading(
        item: item, entry: notes?.entry, compact: compact, close: nil, open: open
      )
      .fixedSize(horizontal: false, vertical: true).padding(.bottom, compact ? 8 : 12)
      if !rows.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          examplesLabel.fixedSize(horizontal: false, vertical: true)
          lines(rows.count)
        }
        .padding(.horizontal, inset)
        .padding(.top, compact ? 1 : 3)
        .padding(.bottom, compact ? 12 : 17)
        .background(
          Color.sheet, in: RoundedRectangle(cornerRadius: WordField.radius, style: .continuous)
        )
        .layoutPriority(2)
      }
      supporting
    }.frame(maxWidth: .infinity, alignment: .top).padding(.bottom, 16)
      .task(id: active ? studyStore.entryRevision : -1) {
        if active {
          var loaded = WordNotes(item, sentence: sentence)
          _ = loaded.restoreLesson(for: item, sentence: sentence)
          let values = await EntryTranslator.shared.cached(loaded.missingTranslations(item.title))
          guard !Task.isCancelled else { return }
          loaded.applyTranslations(values, word: item.title)
          notes = loaded
        }
      }
  }
}

// Keep a term beside its own meaning. Long labels and accessibility text wrap as a unit.
private struct TermRows: Layout {
  func positions(_ width: CGFloat, _ views: Subviews) -> ([CGRect], CGFloat) {
    var frames: [CGRect] = []
    var x: CGFloat = 0, y: CGFloat = 0, bottom: CGFloat = 0
    for view in views {
      let size = view.sizeThatFits(.init(width: width, height: nil))
      if x > 0 && x + size.width > width { x = 0; y = bottom }
      frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
      x += size.width + 18
      bottom = max(bottom, y + size.height)
    }
    return (frames, bottom)
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? subviews.reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.unspecified).width + 18 }
    return CGSize(width: width, height: positions(width, subviews).1)
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (view, rect) in zip(subviews, positions(bounds.width, subviews).0) {
      view.place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                 proposal: ProposedViewSize(rect.size))
    }
  }
}

struct DictionaryMeanings: View {
  let entry: DictionaryEntry
  let near: [String: [String]]
  @State private var all = false
  @Environment(\.dynamicTypeSize) private var type

  private func terms(_ names: [String]) -> some View {
    TermRows {
      ForEach(names, id: \.self) { name in
        NavigationLink {
          DictionaryView(query: name, origin: entry.word)
        } label: {
          HStack(spacing: 5) {
            Text(name).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.right").font(.caption2.bold())
          }.foregroundStyle(WordField.blue).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("related-" + name)
      }
    }
  }

  private func meaning(_ sense: WordSense, number: Int) -> some View {
    let related = near[sense.gloss] ?? []
    let part = ["n": tr("n.", "名词"), "v": tr("v.", "动词"),
                "a": tr("adj.", "形容词"), "s": tr("adj.", "形容词"),
                "r": tr("adv.", "副词")][sense.pos] ?? sense.pos
    let heading = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
    return VStack(alignment: .leading, spacing: 0) {
      heading {
        HStack(spacing: 8) {
          Text(String(number)).font(.footnote.weight(.semibold).monospacedDigit())
            .frame(minWidth: 24, minHeight: 24).background(WordField.wash, in: Circle())
          Text(part).font(.subheadline.weight(.medium))
        }.foregroundStyle(WordField.blue).fixedSize()
        if !sense.translations.isEmpty {
          Text(sense.translations.joined(separator: "、")).font(.headline).lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("entry-gloss-\(number)")
        }
      }.accessibilityAddTraits(.isHeader)
      StudyText(sense.gloss, source: entry.word, size: 17, entryStyle: true)
        .fixedSize(horizontal: false, vertical: true).padding(.top, 9)
      ForEach(Array(sense.samples.prefix(3).enumerated()), id: \.offset) { _, sample in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Image(systemName: "quote.opening").font(.caption2).foregroundStyle(Color.sea)
            .accessibilityHidden(true)
          Text(sample).font(.subheadline).foregroundStyle(WordField.muted)
            .lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }.padding(.top, 9)
      }
      if !related.isEmpty {
        Text(tr("Similar in this sense", "此义近义词")).font(.footnote.weight(.medium))
          .foregroundStyle(WordField.muted).padding(.top, 15)
        terms(related).padding(.bottom, -9)
      }
    }.studyPaper()
  }

  var body: some View {
    let senses = entry.definitions
    ForEach(senses.indices.prefix(4), id: \.self) { i in
      meaning(senses[i], number: i + 1)
    }
    if senses.count > 4 {
      Button {
        all.toggle()
      } label: {
        Label(all ? tr("Show fewer meanings", "收起更多释义") :
          tr("Show \(senses.count - 4) more meanings", "展开其余 \(senses.count - 4) 个释义"),
          systemImage: all ? "chevron.up" : "chevron.down")
          .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
          .background(Color.sheet, in: Capsule())
      }.accessibilityIdentifier("dictionary-expand")
      if all {
        LazyVStack(alignment: .leading, spacing: 12) {
          ForEach(senses.indices.dropFirst(4), id: \.self) { i in
            meaning(senses[i], number: i + 1)
          }
        }
      }
    }
    let forms = entry.forms.filter { $0 != entry.word }
    if !forms.isEmpty || !entry.relatives.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        if !forms.isEmpty {
          Text(tr("Forms", "词形变化")).font(.subheadline.weight(.semibold))
          Text(forms.joined(separator: "  ·  ")).font(.body).lineSpacing(5)
            .padding(.top, 8).textSelection(.enabled)
        }
        if !entry.relatives.isEmpty {
          Text(tr("Word family", "同根词")).font(.subheadline.weight(.semibold))
            .padding(.top, forms.isEmpty ? 0 : 20)
          terms(entry.relatives).padding(.bottom, -9)
        }
      }.studyPaper()
    }
  }
}

struct WordDeepDive: View {
  let item: Material, sentence: String
  @Binding var chosen: String?
  @EnvironmentObject private var audio: Speaker
  @State private var notes: WordNotes?
  @State private var editor = false
  @State private var sources = false

  @EnvironmentObject private var store: Store
  @State private var lesson: SenseLesson?
  @State private var loading = false
  @State private var failure = ""
  @State private var settings = false
  @State private var job: Task<Void, Never>?
  @State private var translating = false
  @State private var translationError = false
  @State private var attempt = 0
  @State private var needsKey = false
  private func loadEntry() async {
    if notes == nil {
      var loaded = WordNotes(item, sentence: sentence)
      lesson = loaded.restoreLesson(for: item, sentence: sentence, profile:store.teachingContext.profileCacheKey)
      notes = loaded
    }
    guard let notes else { return }
    let units = notes.missingTranslations(item.title)
    let service = EntryTranslator.shared
    let known = await service.cached(units)
    guard !Task.isCancelled else { return }
    self.notes?.applyTranslations(known, word: item.title)
    let missing = units.filter { known[$0.key] == nil }
    translationError = false
    needsKey = false
    guard !missing.isEmpty else { return }
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-entry-cache-only") {
        translationError = true
        return
      }
    #endif
    guard ExampleLibrary.configured || !Vault.get("DeepSeek").isEmpty else {
      needsKey = true
      return
    }
    let card = store.base.contains {
      $0.id == item.id && $0.body == item.body && $0.hint == item.hint && $0.example == item.example
    }
    let shareable = notes.shareable(
      item.title, cardLines: ExampleLibrary.cardLines(item, builtInCard: card), builtInCard: card)
    translating = true
    defer { translating = false }
    do {
      for start in stride(from: 0, to: missing.count, by: 8) {
        try Task.checkCancellation()
        let result = try await service.fill(
          Array(missing.dropFirst(start).prefix(8)), tutor: store.tutor, shareable: shareable)
        try Task.checkCancellation()
        self.notes?.applyTranslations(result, word: item.title)
      }
    } catch {
      if !Task.isCancelled { translationError = true }
    }
  }
  @ViewBuilder private var translationStatus: some View {
    if translating {
      HStack(spacing: 8) {
        ProgressView().controlSize(.small)
        Text(tr("Translating missing entries…", "正在按语境补充翻译…"))
      }.accessibilityIdentifier("entry-translating")
    } else if translationError || needsKey {
      Button {
        if needsKey { settings = true } else { attempt += 1 }
      } label: {
        Label(
          needsKey
            ? tr("Set up Ask for translations", "设置 Ask 以补充翻译")
            : tr("Retry missing translations", "重新补充缺失的翻译"),
          systemImage: needsKey ? "gearshape" : "arrow.clockwise"
        )
        .frame(minHeight: 44)
      }.accessibilityIdentifier("entry-translate-retry")
    }
  }
  private func enrich(_ lines: [String]) {
    guard !loading else { return }
    let shared = ExampleLibrary.configured
    guard shared || !Vault.get("DeepSeek").isEmpty else {
      settings = true
      return
    }
    loading = true
    failure = ""
    let card = store.base.contains {
      $0.id == item.id && $0.body == item.body && $0.hint == item.hint && $0.example == item.example
    }
    let builtIn = ExampleLibrary.shareable(item, reading: sentence, builtInCard: card)
    let level = store.data.plan.level
    job = Task { @MainActor in
      defer { loading = false }
      do {
        let context = store.teachingContext
        var ready: SenseLesson?
        if shared {
          ready = try? await ExampleLibrary.shared.lesson(
            item, sentence: sentence, lines: lines, level: level, builtIn: builtIn, custom: !card)
        }
        if ready == nil {
          guard !Vault.get("DeepSeek").isEmpty else { throw Tutor.invalid }
          ready = try await store.tutor.explain(item, excluding: lines, learner:context)
        }
        guard let addition = ready else { return }
        try Task.checkCancellation()
        page = .examples
        lesson = addition
        notes?.translate(addition)
        if let data = try? JSONEncoder().encode(addition) {
          try? data.write(
            to: WordNotes.cacheURL(item, sentence,profile:context.profileCacheKey), options: [.atomic, .completeFileProtection])
        }
      } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
  }
  private enum Page: String, CaseIterable {
    case examples, usage, dictionary
    var title: String {
      switch self {
      case .examples: return tr("Examples", "例句")
      case .usage: return tr("Usage", "用法辨析")
      case .dictionary: return tr("Dictionary", "词典")
      }
    }
    var key: String { self == .dictionary ? "jump-senses" : "entry-" + rawValue }
  }
  @State private var page: Page = .examples
  @State private var translations = true
  @State private var extra = false
  @Environment(\.dismiss) private var dismiss
  private var tabs: some View {
    HStack(spacing: 2) {
      ForEach(Page.allCases, id: \.self) { tab in
        let selected = page == tab
        Button {
          guard !selected else { return }
          audio.stop()
          page = tab
        } label: {
          Text(tab.title).font(.subheadline.weight(selected ? .semibold : .medium))
            .foregroundStyle(selected ? Color.ink : WordField.muted)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
              if selected {
                Capsule().fill(Color.sheet).shadow(color: .black.opacity(0.06), radius: 3, y: 1)
              }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(tab.key)
          .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .padding(3).background(Color.ink.opacity(0.055), in: Capsule())
    .padding(.horizontal, 20).padding(.vertical, 12).background(Color.paper)
  }

  private func card<Content: View>(
    topInset: CGFloat = WordField.inset, @ViewBuilder _ content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 0, content: content)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding([.horizontal, .bottom], WordField.inset).padding(.top, topInset)
      .background(
        Color.sheet, in: RoundedRectangle(cornerRadius: WordField.radius, style: .continuous))
  }

  private func label(_ name: String) -> some View {
    Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
      .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
  }

  private func ask(_ notes: WordNotes) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Button {
        enrich(notes.examples.map { $0[0] })
      } label: {
        HStack(spacing: 9) {
          if loading { ProgressView() } else { InkMark(size: 23) }
          Text(
            loading
              ? tr("Writing examples…", "正在补充例句…") : tr("Ask for examples & usage", "让 Ask 补充例句和辨析")
          )
          .font(.subheadline.weight(.medium))
          Spacer(minLength: 0)
          if !loading { Image(systemName: "chevron.right").font(.caption.bold()) }
        }.foregroundStyle(Color.sea).padding(.horizontal, 14).frame(minHeight: 48)
          .background(WordField.wash, in: Capsule())
      }.buttonStyle(.plain).accessibilityIdentifier("explain-sense").disabled(loading)
      if !failure.isEmpty { Text(failure).font(.footnote) }
    }
  }

  private func localLines(_ rows: ArraySlice<[String]>) -> some View {
    VStack(spacing: 18) {
      ForEach(rows.indices, id: \.self) { i in
        let row = rows[i]
        EntryLine(
          sentence: row[0], word: item.title,
          translation: translations && row.count > 1 ? row[1] : "")
      }
    }
  }

  private func examples(_ notes: WordNotes) -> some View {
    let main = min(3, notes.examples.count)
    let showTranslations =
      lesson != nil || notes.examples.contains { $0.count > 1 && !$0[1].clean.isEmpty }
    let context = notes.contextual == main ? tr("From this lesson", "本课例句") : tr("Examples", "例句")
    let credits = Set(
      notes.examples.compactMap { $0.count > 2 && !$0[2].clean.isEmpty ? $0[2] : nil })
    return VStack(alignment: .leading, spacing: 0) {
      if lesson != nil || main > 0 {
        card(topInset: 3) {
          HStack {
            if lesson != nil {
              label(tr("In this sense", "当前词义")).accessibilityIdentifier("sense-result")
            } else {
              label(context)
            }
            if showTranslations {
              Button {
                translations.toggle()
              } label: {
                HStack(spacing: 5) {
                  Image(systemName: translations ? "eye" : "eye.slash")
                  Text(tr("Translation", "译文"))
                }.font(.footnote.weight(.medium)).foregroundStyle(Color.sea)
                  .frame(minHeight: 44).fixedSize(horizontal: true, vertical: false)
              }.buttonStyle(.plain).accessibilityIdentifier("entry-translations")
                .accessibilityValue(translations ? tr("Visible", "已显示") : tr("Hidden", "已隐藏"))
            }
          }.frame(minHeight: 44).padding(.bottom, 2)
          if let lesson {
            VStack(spacing: 18) {
              ForEach(lesson.examples.indices, id: \.self) { i in
                let row = lesson.examples[i]
                EntryLine(
                  sentence: row.sentence, word: item.title,
                  translation: translations ? row.translation : "")
              }
            }
            Text(tr("Ink · DeepSeek", "由 Ink 使用 DeepSeek 生成"))
              .font(.caption).foregroundStyle(WordField.muted).padding(.top, 14)
          } else {
            localLines(notes.examples.prefix(main))
          }
        }
      }
      if lesson == nil { ask(notes).padding(.top, 12) }
      VStack(spacing: 0) {
        if lesson != nil && main > 0 {
          DisclosureGroup {
            localLines(notes.examples.prefix(main)).padding(.vertical, 10)
          } label: {
            Text(context).frame(minHeight: 48)
          }.accessibilityIdentifier("lesson-contexts")
        }
        if notes.examples.count > main {
          DisclosureGroup(isExpanded: $extra) {
            localLines(notes.examples.dropFirst(main)).padding(.vertical, 10)
          } label: {
            Text(tr("Other contexts", "其他语境") + "  ·  " + String(notes.examples.count - main))
              .frame(minHeight: 48)
          }.accessibilityIdentifier("other-contexts")
        }
        Button {
          editor = true
        } label: {
          Label(tr("Choose another example", "更换例句"), systemImage: "text.quote")
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(
              Rectangle())
        }.foregroundStyle(Color.sea).accessibilityIdentifier("entry-more-examples")
        if !credits.isEmpty {
          DisclosureGroup(isExpanded: $sources) {
            ForEach(credits.sorted(), id: \.self) {
              Text($0).font(.footnote).lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
            }
          } label: {
            Text(tr("Example sources", "例句来源")).frame(minHeight: 46)
          }.font(.subheadline).foregroundStyle(WordField.muted)
        }
      }.padding(.horizontal, 18).padding(.top, 6).font(.callout.weight(.medium))
    }
  }

  private func usage(_ notes: WordNotes) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      if let lesson {
        card {
          label(tr("When to use it", "怎么用"))
          Text(lesson.usage).font(.body).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            .padding(.top, 9)
          if let caution = lesson.caution, !caution.clean.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
              Image(systemName: "lightbulb").foregroundStyle(Color.adaptive(0x966015, 0xf1cc83))
                .accessibilityLabel(tr("Watch out", "易错点"))
              Text(caution).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }.font(.subheadline).foregroundStyle(WordField.muted).padding(.top, 12)
          }
        }
        if !lesson.comparisons.isEmpty {
          card {
            label(tr("Similar words", "近义辨析"))
            ForEach(lesson.comparisons.indices, id: \.self) { i in
              let row = lesson.comparisons[i]
              VStack(alignment: .leading, spacing: 0) {
                link(row.term, sentence: row.sentence)
                Text(row.meaning).font(.callout).foregroundStyle(WordField.muted).lineSpacing(4)
                  .fixedSize(horizontal: false, vertical: true)
                EntryLine(sentence: row.sentence, word: row.term).padding(.top, 8)
              }.padding(.top, i == 0 ? 2 : 16)
            }
          }
        }
        if let tip = item.tip, !tip.clean.isEmpty {
          DisclosureGroup {
            Text(tip).font(.callout).lineSpacing(4)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
          } label: {
            Label(tr("Memory tip", "助记"), systemImage: "pencil.line")
              .font(.subheadline.weight(.semibold)).foregroundStyle(WordField.muted).frame(
                minHeight: 44)
          }.padding(.horizontal, 18).accessibilityIdentifier("entry-tip")
        }
      } else {
        if let tip = item.tip, !tip.clean.isEmpty {
          card {
            label(tr("Memory tip", "助记"))
            Text(tip).font(.body).lineSpacing(4).padding(.top, 9)
          }
        }
        ask(notes)
      }
      if let e = notes.entry, !e.phrases.isEmpty {
        card {
          label(tr("Common phrases", "常用搭配"))
          VStack(spacing: 17) {
            ForEach(e.phrases.indices, id: \.self) { i in
              let pair = e.phrases[i]
              if let phrase = pair.first {
                EntryLine(
                  sentence: phrase, word: item.title,
                  translation: pair.count > 1 ? WordNotes.phraseGloss(pair[1]) : "")
              }
            }
          }.padding(.top, 13)
        }
      }
    }
  }

  private func dictionary(_ notes: WordNotes) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      if let e = notes.entry, !e.definitions.isEmpty || !e.zh.clean.isEmpty {
        if e.definitions.isEmpty { card { Text(e.zh).lineSpacing(5) } }
        DictionaryMeanings(entry: e, near: notes.near)
      } else {
        card {
          if EntryBatch.valid(item.body) {
            label(tr("Course meaning", "本课释义"))
            Text(item.body).font(.headline).padding(.vertical, 6)
            if let hint = item.hint, !hint.isEmpty { Text(hint).lineSpacing(4).padding(.bottom, 8) }
          }
          Text(tr("No offline dictionary entry for this expression.", "本机词典未收录这个表达。"))
            .font(.callout).foregroundStyle(WordField.muted)
        }
        if lesson == nil { ask(notes) }
      }
    }
  }

  private func link(_ term: String, sentence: String = "") -> some View {
    NavigationLink {
      DictionaryView(query: term, sentence: sentence, origin: item.title)
    } label: {
      HStack {
        Text(term).font(
          .system(.title3, design: .rounded, weight: .semibold))
        Spacer()
        Image(systemName: "chevron.right").font(.caption.bold())
      }.foregroundStyle(Color.sea).frame(minHeight: 44).contentShape(Rectangle())
    }.accessibilityIdentifier("related-" + term)
  }

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
        EntryHeading(
          item: item, entry: notes?.entry, compact: false, close: { dismiss() }, open: nil
        )
        .padding(.horizontal, 20).padding(.top, 12)
        Section {
          if let notes {
            VStack(alignment: .leading, spacing: 8) {
              if page != .usage {
                translationStatus.font(.footnote).foregroundStyle(Color.sea).padding(
                  .horizontal, 12)
              }
              switch page {
              case .examples: examples(notes)
              case .usage: usage(notes)
              case .dictionary: dictionary(notes)
              }
            }.padding(.horizontal, 20).padding(.bottom, 32)
              .environment(\.studyAccent, WordAnswer.target)
          }
        } header: {
          tabs
        }
      }
    }.id(page).padding(.top, 8).background(Color.paper.ignoresSafeArea()).foregroundStyle(Color.ink)
      .tint(Color.sea).toolbar(.hidden, for: .navigationBar)
      .task(id: attempt) { await loadEntry() }
      .sheet(isPresented: $settings, onDismiss: { attempt += 1 }) { Settings() }
      .sheet(isPresented: $editor) { ExampleEditor(item: item, chosen: $chosen) }
      .onDisappear {
        job?.cancel()
        audio.stop()
      }
  }
}
struct SenseLesson: Codable {
  struct Example: Codable {
    let sentence, translation: String
  }
  var originals: [Example]? = nil
  var caution: String? = nil
  let usage: String
  let examples: [Example]
  let comparisons: [RelatedExpression]

  func valid(for item: Material, excluding: [String]) -> Bool {
    let terms = Set(comparisons.map { $0.term.key })
    let lines = Set(examples.map { $0.sentence.key })
    return (12...480).contains(usage.clean.count) && examples.count == 3
      && lines.count == 3 && lines.isDisjoint(with: excluding.map(\.key))
      && examples.allSatisfy {
        (8...240).contains($0.sentence.count) && (2...240).contains($0.translation.clean.count)
          && PhotoBrief.has($0.sentence.key, item.title.key)
      } && comparisons.count == 2 && terms.count == 2 && !terms.contains(item.title.key)
      && comparisons.allSatisfy(\.valid)
  }
}

extension Tutor {
  func explain(_ item: Material, excluding: [String], learner: [String:String] = [:]) async throws -> SenseLesson {
    try await ask(
      "Explain a word in context",
      """
      Explain the supplied word in its intended sense. Adjust the explanation and fictional examples to the learner’s level and field. Never reveal personal details.
      In "usage" write ONE concise Chinese sentence about when to use the word (at most 45 Chinese characters).
      In "caution" write a different, specific mistake to avoid (at most 38 Chinese characters).
      In "originals" copy the first two supplied example sentences exactly with their Chinese translations,
      or fewer if fewer are given. Give exactly 3 NEW
      short contemporary examples in distinctly different situations, all preserving this sense.
      Translate each naturally into Chinese. Compare with 2 easily confused or closely related
      expressions. For each, write one concise Chinese contrast (max 36 characters) and an English
      example which illustrates the difference. Each English sentence must include its own exact
      term as given, as a whole word or phrase. Do not reuse any provided example.
      Return {"usage":"...","caution":"...","originals":[{"sentence":"...","translation":"..."}],"examples":[{"sentence":"...","translation":"..."}],
      "comparisons":[{"term":"...","meaning":"...","sentence":"..."}]}.
      """,
      [
        "learner": learner, "word": item.title, "sense": String(item.definition.prefix(400)),
        "hint": String((item.hint ?? "").prefix(300)),
        "examples": excluding.prefix(5).map { String($0.prefix(300)) },
      ]
    ) { (lesson: SenseLesson) in
      lesson.valid(for: item, excluding: excluding)
    }
  }
}
