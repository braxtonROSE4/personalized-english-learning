import Foundation
import SwiftUI

func tr(_ english: String, _ chinese: String) -> String {
  Preferences.current.string(forKey: "language") == "zh" ? chinese : english
}
extension String {
  var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  var key: String {
    clean.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  }
}
struct Problem: LocalizedError {
  let errorDescription: String?
  init(_ text: String) { errorDescription = text }
}
enum Kind: String, Codable, CaseIterable {
  case word, reading, listening
  var label: String {
    switch self {
    case .word: return tr("Vocabulary", "词汇")
    case .reading: return tr("Reading", "阅读")
    case .listening: return tr("Listening", "听力")
    }
  }
  var icon: String {
    switch self {
    case .word: return "textformat.abc"
    case .reading: return "book"
    case .listening: return "headphones"
    }
  }
}
struct Source: Codable, Hashable {
  var title: String
  var url: String
  var link: URL? {
    guard let u = URL(string: url), u.scheme == "https", u.host != nil, u.user == nil,
      u.password == nil
    else { return nil }
    return u
  }
}
struct Quiz: Codable, Hashable {
  var question: String
  var choices: [String]
  var answer: Int
  var reason: String
}
struct Material: Codable, Hashable, Identifiable {
  var id = UUID().uuidString
  var kind: Kind
  var title: String
  var body: String
  var hint: String?
  var example: String?
  var topic: String?
  var opener: String?
  var reply: String?
  var tip: String?
  var credit: String?
  var words: [String]?
  var prompt: String?
  var quiz: [Quiz]?
  var sources: [Source]?
  var photoSubject: String?
  var isTerm: Bool {
    kind == .word && !["spoken/", "usage/", "句/", "式/", "用/"].contains(where: id.hasPrefix)
  }
  var firstExample: String { example?.components(separatedBy: "\n").first ?? "" }
  var gap: String? {
    let line = firstExample
    let pattern = "(?i)(?<![a-z])" + NSRegularExpression.escapedPattern(for: title) + "(?![a-z])"
    guard !title.isEmpty, line.range(of: pattern, options: .regularExpression) != nil else {
      return nil
    }
    return line.replacingOccurrences(of: pattern, with: "____", options: .regularExpression)
  }
  func validate(generated: Bool = false) throws {
    let qs = quiz ?? []
    guard !id.clean.isEmpty, id.count <= 250, !title.clean.isEmpty, title.count <= 240,
      !body.clean.isEmpty, body.count <= 40000,
      (sources ?? []).allSatisfy({ $0.link != nil }), qs.count <= 15,
      qs.allSatisfy({ q in
        q.choices.count == 3 && Set(q.choices.map(\.key)).count == 3
          && q.choices.indices.contains(q.answer) && !q.reason.clean.isEmpty
          && !q.question.clean.isEmpty && q.choices.allSatisfy { !$0.clean.isEmpty }
      }),
      !generated || kind == .word || qs.count == 3
    else { throw Problem(tr("Invalid lesson or question. Nothing was changed.", "材料或题目无效，未保存修改。")) }
  }
}
struct Plan: Codable, Equatable {
  var daily = 10, total = 3000, level = "B1", interest = "", goal = "", end = ""
  var personal: LearnerProfile?
  // Older archives used daily as the maximum number of reviews.
  var reviewLimit: Int? = 120
  var reviewCap: Int { reviewLimit ?? daily }
  func quota(_ before: Int, day: String) -> Int {
    let left = max(0, total - before)
    guard !end.isEmpty else { return min(left, daily) }
    guard end >= day else { return 0 }
    return Int(ceil(Double(left) / Double(max(1, Day.distance(day, end) + 1))))
  }
  var valid: Bool {
    personal?.valid != false && (0...20000).contains(reviewCap) && (1...20000).contains(daily) && (1...20000).contains(total)
      && ["A1", "A2", "B1", "B2", "C1", "C2"].contains(level) && interest.count <= 500
      && goal.count <= 500 && (end.isEmpty || Day.date(end) != nil)
  }
}
enum Day {
  static var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = .current
    return c
  }
  static func key(_ date: Date = Date()) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
  }
  static func date(_ key: String) -> Date? {
    let p = key.split(separator: "-").compactMap { Int($0) }
    guard p.count == 3, (1...9999).contains(p[0]), (1...12).contains(p[1]), (1...31).contains(p[2]),
      let d = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])),
      Self.key(d) == key
    else { return nil }
    return d
  }
  static func distance(_ a: String, _ b: String) -> Int {
    calendar.dateComponents([.day], from: date(a) ?? Date(), to: date(b) ?? Date()).day ?? 0
  }
  static func add(_ key: String, _ n: Int) -> String {
    let d = date(key) ?? Date()
    return Self.key(calendar.date(byAdding: .day, value: n, to: d) ?? d)
  }
}
enum Mode: String, Codable, CaseIterable, Identifiable {
  case meaning = "识义"
  case recall = "提取"
  case dictation = "听写"
  case gap = "句式"
  case choice = "选择"
  case dialogue = "口语表达"
  case listen = "听辨"
  var id: String { rawValue }
  var name: String {
    tr(
      ["Vocabulary", "Recall", "Dictation", "Fill in", "Choose", "Dialogue", "Listen first"][
        Self.allCases.firstIndex(of: self)!], rawValue)
  }
  var icon: String {
    [
      "textformat.abc", "rectangle.on.rectangle", "waveform", "text.append", "checklist",
      "bubble.left.and.bubble.right", "ear",
    ][Self.allCases.firstIndex(of: self)!]
  }
  func supports(_ m: Material) -> Bool {
    switch self {
    case .gap: return m.gap != nil
    case .dialogue: return m.opener != nil
    default: return m.kind == .word
    }
  }
}
// A scheduled review counts towards the daily budget, but does not introduce a word.
enum MacCredit: String, Codable { case new, review, other }
struct MacStudy: Codable {
  let id: UUID
  let day: String
  let article: String?
  let reviewOrder: [String]
  let focus: [String]
  let tasks: [String: [String]]
  let positions: [String: Int]
}

struct Attempt: Codable, Identifiable {
  var id = UUID().uuidString
  var item: String, day: String, mode: Mode, rating: Int, title: String
  var question: String?, response: String?, answer: String?, correct: Bool?
  var macCredit: MacCredit?
  var practiceOnly: Bool?
  var usedHint: Bool?
}
struct Recall: Codable, Equatable {
  var day: String, s: Double, d: Double
}
struct Memory: Codable, Equatable {
  var item: String, mode: Mode, due: String, rating: Int, state: Recall, prior: Recall?
  static func key(_ item: String, _ mode: Mode) -> String { mode.rawValue + "/" + item }
  // FSRS 6, same parameters and retention as the desktop app. One observation per skill per day.
  static func project(_ id: String, _ mode: Mode, _ day: String, _ rating: Int, _ previous: Memory?)
    -> Memory
  {
    var old = previous?.state
    if let p = previous, p.state.day >= day {
      if p.state.day > day || rating >= p.rating { return p }
      old = p.prior
    }
    let r = Double(rating)
    var s = [0.212, 1.2931, 2.3065][rating - 1]
    var d = 6.4133 - exp(0.8334 * (r - 1)) + 1
    if let o = old {
      let elapsed = Double(max(0, Day.distance(o.day, day)))
      let retr = pow(1 + (pow(0.9, -1 / 0.1542) - 1) * elapsed / o.s, -0.1542)
      if rating == 1 {
        s = min(
          1.4835 * pow(o.d, -0.0614) * (pow(o.s + 1, 0.2629) - 1) * exp((1 - retr) * 1.6483),
          o.s / exp(0.5425 * 0.0912))
      } else {
        s =
          o.s
          * (1 + exp(1.8722) * (11 - o.d) * pow(o.s, -0.1666) * (exp((1 - retr) * 0.796) - 1)
            * (rating == 2 ? 0.6014 : 1))
      }
      d = 0.001 * (7.4133 - exp(0.8334 * 3)) + 0.999 * (o.d + (10 - o.d) * (-3.0194 * (r - 3)) / 9)
    }
    s = max(0.001, s)
    let days = Int(min(36500, max(1, s.rounded(.toNearestOrEven))))
    return Memory(
      item: id, mode: mode, due: Day.add(day, days), rating: rating,
      state: Recall(day: day, s: s, d: min(10, max(1, d))), prior: old)
  }
}

struct Batch: Codable, Identifiable, Equatable {
  var id = UUID().uuidString
  var revision: Int, items: [Material]
  var plan: Plan?
  var change: StudyChange?
}
struct Message: Codable, Identifiable {
  var id = UUID().uuidString
  var user: Bool, text: String
  var sources: [Source]?
  var context: String?
  var localOnly: Bool?
  var tools: [String]?
  var passageID: String?
}
struct AskConversation: Codable, Identifiable {
  let id: String
  var title: String?
  var updated: Date?
  var messages: [Message]

  var name: String {
    if let title, !title.clean.isEmpty { return title }
    let text = messages.first(where: { $0.user })?.text ?? messages.first?.text ?? ""
    return String(text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(80))
  }
}

// Keep only the open thread in Archive.messages. The model must never receive stored threads.
struct AskHistory: Codable {
  var current = "original"
  var title: String?
  var updated: Date?
  var previous = [AskConversation]()
  var receiptOwner: String?
}

struct Undo: Codable {
  var revision: Int, materials: [Material], plan: Plan, answers: [String: [Int]],
    completed: Set<String>, ids: [String]
  var lists: [String: [String]]?
  var backup: StudyBackup?
}
struct Archive: Codable {
  var studyEvents: [Date]?
  var mac: MacStudy?
  var learner: LearningState?
  var course: Course?
  var plan = Plan()
  var materials = [Material]()
  var attempts = [Attempt]()
  var memory = [String: Memory]()
  var notes = [String: String]()
  var saved = Set<String>()
  var answerDates: [String: [String]]?
  var answers = [String: [Int]]()
  var completed = Set<String>()
  var revision = 0
  var messages = [Message]()
  var askHistory: AskHistory?
  var pending: Batch?
  var undo: Undo?
  var lastApplied: String?
  var imported: Bool?
  var clips: [StudyClip]?
  var live: LiveSession?
  var pastChats: [LiveSession]?
  var exampleTopic: String?
  var exerciseDays: [String: Int]?
  var lists: [String: [String]]?
}
struct Library: Decodable {
  let items: [Material], groups: [String: [String]]
}
struct TaskCard: Identifiable {
  let item: Material, mode: Mode
  var scheduledMode: Mode?
  var skill: Mode { scheduledMode ?? mode }
  var id: String { Memory.key(item.id, skill) }
}
struct Round: Identifiable {
  let id = UUID()
  var cards: [TaskCard]
  var remaining = [TaskCard]()
}

enum Preferences {
  static let current: UserDefaults = {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
        let name = "com.sikaili.englishpractice.uitests.isolated"
        let prefs = UserDefaults(suiteName: name)!
        prefs.removePersistentDomain(forName: name)
        return prefs
      }
    #endif
    return .standard
  }()
}

extension Archive {
  var askID: String { askHistory?.current ?? "original" }
  var ownsReceipt: Bool { (askHistory?.receiptOwner ?? "original") == askID }
  var activeAsk: AskConversation {
    AskConversation(id: askID, title: askHistory?.title, updated: askHistory?.updated, messages: messages)
  }
  var conversations: [AskConversation] {
    var all = askHistory?.previous ?? []
    if !messages.isEmpty { all.insert(activeAsk, at: 0) }
    return all.sorted { ($0.updated ?? .distantPast) > ($1.updated ?? .distantPast) }
  }
}
