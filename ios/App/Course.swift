import Foundation

struct Outline: Codable, Equatable {
  var goal: String, audience: String, success: String, interest: String
  var minutes: Int, weekdays: [Int], units: [String]
  var level = "B1"
  var focus = ""
  var valid: Bool {
    [goal, audience, success].allSatisfy { !$0.clean.isEmpty && $0.count <= 500 }
      && (5...60).contains(minutes) && !weekdays.isEmpty
      && weekdays.allSatisfy { (1...7).contains($0) }
      && Set(weekdays).count == weekdays.count && (1...8).contains(units.count)
      && units.allSatisfy { !$0.clean.isEmpty && $0.count <= 250 } && interest.count <= 300
      && focus.count <= 60
  }
  func calendar(from day: String) -> [SessionPlan] {
    var d = day
    return units.enumerated().flatMap { week, unit in
      weekdays.indices.map { i in
        d = next(d)
        defer { d = Day.add(d, 1) }
        return SessionPlan(
          day: d, week: week + 1, action: unit, check: i == weekdays.count - 1, position: i + 1)
      }
    }
  }
  func next(_ start: String) -> String {
    for i in 0..<7 {
      let d = Day.add(start, i)
      if weekdays.contains(Day.calendar.component(.weekday, from: Day.date(d) ?? Date())) {
        return d
      }
    }
    return start
  }
}

struct CourseQuiz: Codable, Equatable {
  let text: String, question: String, choices: [String], answer: Int, quote: String
  var valid: Bool {
    (30...3500).contains(text.count) && !question.clean.isEmpty && question.count <= 400
      && choices.count == 3 && Set(choices.map(\.key)).count == 3
      && choices.allSatisfy { !$0.clean.isEmpty && $0.count <= 300 }
      && choices.indices.contains(answer) && quote.clean.count >= 8 && text.contains(quote.clean)
  }
}
struct Expression: Codable, Equatable { let english: String, chinese: String }
struct Packet: Codable, Equatable {
  let title: String, terms: [Expression], listen: CourseQuiz, read: CourseQuiz, prompt: String,
    hints: [String]
  var transfer: String
  var photoSubject: String?
  var phrase: String { terms.first?.english.clean ?? "" }
  func valid(_ brief: Recipe) -> Bool { issues(brief).isEmpty }
  // Only descriptors from this list go back as repair instructions. Keep
  // generated strings and profile data out of the validation messages.
  func issues(_ brief: Recipe) -> [String] {
    var errors = [String]()
    if title.clean.isEmpty || title.count > 100 {
      errors.append("Use a title of 1 to 100 characters.")
    }
    if terms.count != brief.count || Set(terms.map { $0.english.key }).count != terms.count {
      errors.append("Include exactly \(brief.count) distinct English expressions.")
    }
    for (i, term) in terms.enumerated() {
      if term.english.clean.isEmpty || term.english.count > 60 || term.chinese.clean.isEmpty
        || term.chinese.count > 200
      {
        errors.append("Term \(i+1) needs English (1-60 characters) and Chinese (1-200 characters).")
      } else if !(listen.text + " " + read.text).key.contains(term.english.key) {
        errors.append("Use term \(i+1) word for word in listen.text or read.text.")
      }
    }
    if !brief.target.isEmpty && phrase.key != brief.target.key {
      errors.append("Set the first term to the supplied target, without changing its form.")
    }
    for (name, q) in [("listen", listen), ("read", read)] {
      if !q.text.key.contains(phrase.key) {
        errors.append(
          "Include the first term verbatim in \(name).text, without inflecting any word. Use a subject such as we or a modal such as can."
        )
      }
      if !q.valid {
        if q.quote.clean.count < 8 || !q.text.contains(q.quote.clean) {
          errors.append(
            "Copy \(name).quote exactly from \(name).text, at least 8 characters, preserving case and punctuation."
          )
        } else {
          errors.append(
            "Check \(name): text 30-950 characters, question 1-400, three unique nonempty choices of at most 300 characters and a zero-based answer index."
          )
        }
      }
    }
    if listen.text.key == read.text.key { errors.append("Use two different texts.") }
    if !(10...600).contains(prompt.count) || !(10...600).contains(transfer.count)
      || transfer.key == prompt.key
    {
      errors.append("Use distinct prompt and transfer questions of 10-600 characters.")
    }
    if transfer.key.contains(phrase.key) {
      errors.append(
        "Remove the entire first expression from transfer. Use a paraphrase in a new situation.")
    }
    if hints.count != 3 || !hints.allSatisfy({ (1...500).contains($0.clean.count) }) {
      errors.append("Write exactly three hints, 1-500 characters each.")
    }
    return errors
  }
}
struct Recipe: Codable, Equatable {
  let day: String, minutes: Int, count: Int, topic: String, target: String, support: String,
    level: String
}
struct SessionPlan: Codable, Identifiable, Equatable {
  var id = UUID()
  var day: String, week: Int, action: String, check: Bool, position: Int
  var recipe: Recipe?
  var packet: Packet?
  var preparedEarly: Bool?
  var step = 0
  var heard = false
  var transcript = false
  var hint = 0
  var finished: String?
  var task: String {
    if check { return tr("Check · ", "周测 · ") + action }
    return [
      tr("Explain · ", "解释 · "), tr("Compare · ", "比较 · "), tr("Demonstrate · ", "演示 · "),
      tr("Defend · ", "论证 · "), tr("Summarize · ", "总结 · "), tr("Rehearse · ", "排练 · "),
    ][(position - 1) % 6] + action
  }
}
enum Delivery: String, Codable {
  case voice, corrected, typed, listening, reading
  var label: String {
    switch self {
    case .voice: return tr("Voice", "语音")
    case .corrected: return tr("Edited transcript", "修订转写")
    case .typed: return tr("Typed", "打字")
    case .listening: return tr("Listening", "听力")
    case .reading: return tr("Reading", "阅读")
    }
  }
}
enum Verdict: String, Codable { case clear, style, grammar, meaning }
struct Advice: Codable, Equatable {
  let result: Verdict, suggestion: String, reason: String, followUp: String
  var pass: Bool { result == .clear || result == .style }
  var valid: Bool {
    [suggestion, reason, followUp].allSatisfy { (1...800).contains($0.clean.count) }
  }
}
enum CourseTurn: String, Codable { case listen, read, first, follow, retry, transfer }
struct Evidence: Codable, Identifiable, Equatable {
  var id = UUID()
  let lesson: UUID, date: String, at: Date, kind: CourseTurn, mode: Delivery, hint: Int,
    question: String, answer: String, phrase: String
  var advice: Advice?
  var correct: Bool?
  var dispute = false
  var needsVoice = false
  var meetsMode: Bool { !needsVoice || mode == .voice }
  var independent: Bool {
    correct == true && hint == 0 && mode != .corrected && kind != .retry && !dispute
  }
  var eligible: Bool { correct != nil && !dispute && kind != .retry }
  var outcome: String {
    if dispute { return tr("Excluded", "已排除") }
    guard let correct else { return tr("Unrated", "未评估") }
    if !correct { return tr("Try again", "需重练") }
    if !meetsMode { return tr("Voice still pending", "仍需口语复测") }
    return independent ? tr("Independent", "独立完成") : tr("With help", "借助帮助")
  }
}
struct Revisit: Codable, Identifiable, Equatable {
  var id = UUID()
  let source: UUID, lesson: UUID, spoken: Bool
  var day: String, earliest: Date
  var paused = false
  var hint = 0
  func available(_ today: String, _ now: Date) -> Bool {
    !paused && day <= today && earliest <= now
  }
  mutating func postpone(_ today: String, _ now: Date) {
    day = Day.add(today, 1)
    earliest = now.addingTimeInterval(8 * 3600)
    hint = 0
  }
}
struct TimeBudget {
  let minutes: Int, reviews: Int, cards: Int, lesson: Int, extra: Int
  init(_ total: Int, _ due: Int, _ rechecks: Int, _ current: SessionPlan?) {
    minutes = total
    let left = current.map { max(0, 5 - $0.step) } ?? 0
    let reserve = (current?.step ?? 0) > 0 ? left : 0
    reviews = min(rechecks, max(0, total - reserve) / 2)
    cards = min(due, max(0, total - reserve - 2 * reviews) * 2)
    let room = total - reviews * 2 - (cards + 1) / 2
    lesson = current == nil ? 0 : max(left, room)
    extra = max(0, lesson - room)
  }
}

struct Course: Codable, Equatable {
  var plan: Outline, sessions: [SessionPlan]
  var past = [SessionPlan]()
  var evidence = [Evidence]()
  var queue = [Revisit]()
  var pending: Evidence?
  var auto = true, adapt = true
  var specialDay = "", minutes: Int?, topic = "", extraDay = ""
  var current: SessionPlan? { sessions.first { $0.finished == nil } }
  func lesson(_ id: UUID) -> SessionPlan? {
    sessions.first { $0.id == id } ?? past.first { $0.id == id }
  }
  func turn(_ id: UUID, _ kind: CourseTurn) -> Evidence? {
    evidence.last { $0.lesson == id && $0.kind == kind }
  }
  func due(_ today: String, _ now: Date = Date()) -> [Revisit] {
    queue.filter { $0.available(today, now) }
  }
  func budget(_ today: String, _ cards: Int, _ now: Date = Date()) -> TimeBudget {
    TimeBudget(
      specialDay == today ? minutes ?? plan.minutes : plan.minutes, cards, due(today, now).count,
      current?.day == today ? current : nil)
  }
  mutating func schedule(_ today: String, skip: Bool = false) {
    guard let current, skip || current.day < today else { return }
    var d = skip ? Day.add(max(today, current.day), 1) : today
    for i in sessions.indices where sessions[i].finished == nil {
      d = plan.next(d)
      sessions[i].day = d
      d = Day.add(d, 1)
    }
  }
  mutating func update(_ change: (inout SessionPlan) -> Void) {
    if let i = sessions.firstIndex(where: { $0.finished == nil }) { change(&sessions[i]) }
  }
  func recent(_ today: String) -> [Evidence] {
    evidence.filter { $0.date >= Day.add(today, -6) && $0.date <= today && $0.eligible }
  }
  func weakness(_ today: String) -> Evidence? {
    guard adapt else { return nil }
    let valid = recent(today).filter {
      $0.mode != .corrected && sessions.map(\.id).contains($0.lesson)
    }
    var groups = [String: [Evidence]]()
    for e in valid.reversed() where e.correct == false || e.independent {
      let key = e.mode.rawValue + "|" + e.phrase.key
      groups[key, default: []].append(e)
      if let pair = groups[key], pair.count == 2, pair.allSatisfy({ $0.correct == false }) {
        return pair[0]
      }
    }
    return nil
  }
  func recipe(_ today: String, _ cards: Int) -> Recipe {
    let time = budget(today, cards).lesson
    let weak = weakness(today)
    let target = weak?.phrase ?? plan.focus.clean
    return Recipe(
      day: today, minutes: time, count: weak != nil || time < 12 ? 1 : (time < 25 ? 2 : 3),
      topic: specialDay == today && !topic.clean.isEmpty ? topic : plan.interest, target: target,
      support: weak?.mode.rawValue ?? "", level: plan.level)
  }
  // A preview is a real packet for the next scheduled day. Never carry its
  // extra support into a changed course, or rewrite a lesson already started.
  mutating func reconcilePreview(_ today: String, due: Int) {
    guard let next = current, next.preparedEarly == true, next.step == 0 else { return }
    let wanted = recipe(next.day, next.day == today ? due : 0)
    guard let saved = next.recipe, !wanted.support.isEmpty, saved.day == next.day,
      saved.target == wanted.target, saved.support == wanted.support, saved.topic == wanted.topic,
      saved.level == wanted.level, saved.count == wanted.count,
      // Cards and recall tasks can shrink the time slot overnight. Keep the
      // single-expression lesson unless the learner lowered the time limit.
      saved.minutes <= (specialDay == next.day ? minutes ?? plan.minutes : plan.minutes)
    else {
      update {
        $0.packet = nil
        $0.recipe = nil
        $0.preparedEarly = nil
      }
      return
    }
    if next.day == today { update { $0.preparedEarly = nil } }
  }
  mutating func enqueue(_ e: Evidence, _ today: String, _ now: Date) {
    guard e.advice != nil, !e.dispute,
      !queue.contains(where: { lesson($0.lesson)?.packet?.phrase.key == e.phrase.key })
    else { return }
    var r = Revisit(
      source: e.id, lesson: e.lesson, spoken: e.mode == .voice, day: today, earliest: now)
    r.postpone(today, now)
    queue.append(r)
  }
  mutating func exposed(_ phrase: String, _ today: String, _ now: Date) {
    for i in queue.indices where lesson(queue[i].lesson)?.packet?.phrase.key == phrase.key {
      queue[i].postpone(today, now)
    }
  }
  mutating func resolve(_ submitted: Evidence, _ today: String, _ now: Date) {
    var entry = submitted
    entry.needsVoice =
      entry.kind == .transfer && queue.contains { $0.lesson == entry.lesson && $0.spoken }
    guard pending?.id == entry.id, !evidence.contains(where: { $0.id == entry.id }) else { return }
    pending = nil
    evidence.append(entry)
    if entry.kind != .transfer { exposed(entry.phrase, today, now) }
    if entry.kind == .transfer {
      guard let i = queue.firstIndex(where: { $0.lesson == entry.lesson }) else { return }
      var r = queue.remove(at: i)
      if !entry.independent || (r.spoken && entry.mode != .voice) {
        r.postpone(today, now)
        queue.append(r)
      }
    } else {
      update { p in
        p.hint = 0
        if entry.kind == .first { p.step = entry.advice == nil ? 5 : 4 }
        if entry.kind == .follow { p.step = 5 }
      }
    }
  }
}

extension Course {
  mutating func exclude(_ e: Evidence, _ date: String, _ now: Date) {
    guard let i = evidence.firstIndex(where: { $0.id == e.id }), !evidence[i].dispute else {
      return
    }
    evidence[i].dispute = true
    if e.kind == .transfer && e.independent && e.meetsMode && turn(e.lesson, .transfer)?.id == e.id
    {
      enqueue(e, date, now)
    }
  }
}
