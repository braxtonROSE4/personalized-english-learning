import Foundation

struct Blend: Codable, Equatable {
  var primary: String, share: Int, fallback: String, until: String?
  var keepStocked: Bool?, lastRefill: String?
  func active(_ day: String) -> Bool { until.map { day < $0 } ?? true }
}
struct ResponseRecord: Codable, Equatable {
  var cue: String, answer: String, date: String, mode: Delivery, feedback: Advice
}
struct Situation: Codable, Equatable, Identifiable {
  var id = UUID()
  var topic: String, cue: String, example: String, next: String
  var response: String?, feedback: Advice?, date: String?, mode: Delivery?, nextDate: String?
  var history: [ResponseRecord]?, voiceOnly: Bool?
  var passed = false
}
struct LearningState: Codable, Equatable {
  var source = ""
  var blend: Blend?
  var today: String?, minutes: Int?
  var encountered = [String]()
  var known = Set<String>()
  var drills = [Situation]()
  var watch: String?
  var refreshed: String?
  func budget(_ day: String) -> Int? { today == day ? minutes : nil }
  func mix(_ day: String) -> Blend? {
    guard let blend, blend.active(day) else { return nil }
    return blend
  }
}
struct StudyChange: Codable, Equatable {
  var day: String, state: LearningState
  var lists: [String: [String]]
  var shift = false, confirm = false
  var operations = [String]()
  var notice = [String]()
  var members = [String]()
}
struct StudyBackup: Codable {
  let state: LearningState?, course: Course?, day: String
}
struct Selection {
  var cards: [TaskCard], main: Int, other: Int
  var shortage: Int = 0
}
extension Store {
  var learner: LearningState {
    data.learner ?? LearningState(source: Preferences.current.string(forKey: "dailyList") ?? "")
  }
  var dailySource: String { learner.mix(today)?.primary ?? learner.source }
  var encountered: [TaskCard] {
    learner.encountered.compactMap { id in
      guard let m = index[id], !learner.known.contains(id), first[id] == nil else { return nil }
      return TaskCard(item: m, mode: .meaning)
    }
  }
  var availableMinutes: Int? { learner.budget(today) }
  var dailyLimit: Int {
    guard let m = availableMinutes else { return quota }
    let costly = data.attempts.suffix(20).filter { $0.rating == 1 }.count >= 6
    let oldAttempts = max(0, data.attempts.filter { $0.day == today }.count - learned)
    let courseTime = course?.budget(today, due.count)
    let reserved = courseTime.map { $0.lesson + 2 * $0.reviews } ?? 0
    let left = max(0, (m - reserved) * 60 - (due.count + oldAttempts) * 30)
    return min(quota, max(learned, left / (costly ? 90 : 60)))
  }
  func setSource(_ name: String) {
    guard listKeys.contains(name) else { return }
    var state = learner
    state.source = name
    state.blend = nil
    edit { $0.learner = state }
  }
  var schedule: Selection {
    let limit = max(0, min(10, dailyLimit - learned))
    guard let blend = learner.mix(today) else {
      let cards = Array(newCards(in: learner.source).prefix(limit))
      return Selection(cards: cards, main: cards.count, other: 0)
    }
    let sourceFirst = listMembers(blend.primary)
    let primaryIDs = Set(sourceFirst.map(\.id))
    let previous = todayWords.filter { primaryIDs.contains($0.id) }.count
    let requested = max(0, min(limit, ((learned + limit) * blend.share + 50) / 100 - previous))
    let possible = sourceFirst.filter {
      $0.isTerm && first[$0.id] == nil && !learner.known.contains($0.id)
    }
    var chosen = Array(possible.prefix(requested))
    let shortage = requested - chosen.count
    let pool = groupPool(blend.fallback)
    var secondary = 0
    for m in pool
    where chosen.count < limit && m.isTerm && first[m.id] == nil && !learner.known.contains(m.id)
      && !primaryIDs.contains(m.id)
    {
      chosen.append(m)
      secondary += 1
      if chosen.count == limit { break }
    }
    if chosen.count < limit {
      chosen.append(
        contentsOf: possible.dropFirst(chosen.count - secondary).prefix(limit - chosen.count))
    }
    return Selection(
      cards: chosen.map { TaskCard(item: $0, mode: .meaning) }, main: chosen.count - secondary,
      other: secondary, shortage: shortage)
  }
  func groupPool(_ key: String) -> [Material] {
    if key.hasPrefix("list/") { return listMembers(key) }
    if let g = groups[key] {
      var seen = Set<String>()
      return g.compactMap { w in
        guard let id = terms[w.key], seen.insert(id).inserted else { return nil }
        return index[id]
      }
    }
    if key == "personal" { return data.materials }
    return catalog
  }
  var extraFocus: [TaskCard] {
    guard let mix = learner.mix(today) else { return [] }
    return listMembers(mix.primary).filter { first[$0.id] == nil && !learner.known.contains($0.id) }
      .prefix(10).map { TaskCard(item: $0, mode: .meaning) }
  }
  var sourceCaption: String {
    guard let mix = learner.mix(today) else { return listName(learner.source) }
    let pair =
      mix.share == 100
      ? listName(mix.primary)
      : "\(mix.share)% " + listName(mix.primary) + " · \(100-mix.share)% " + listName(mix.fallback)
    return pair + (mix.until.map { tr(" through ", " 至 ") + Day.add($0, -1) } ?? "")
  }
  var distribution: String {
    let selected = schedule
    guard let mix = learner.mix(today) else {
      let n = selected.cards.count
      if n == 0 { return tr("No new words scheduled", "暂无新词") }
      return tr(n == 1 ? "1 new word" : "\(n) new words", "\(n) 个新词")
        + (learner.source.isEmpty ? "" : " · " + listName(learner.source))
    }
    return "\(selected.main) " + listName(mix.primary)
      + (selected.other > 0 ? " + \(selected.other) " + listName(mix.fallback) : "")
      + (selected.shortage > 0
        ? tr(" · short by \(selected.shortage)", " · 主词表少 \(selected.shortage) 个") : "")
  }
  var pace: String {
    let p = data.plan
    let remaining = max(0, data.plan.total - first.count)
    let postponed = max(0, quota - dailyLimit)
    if remaining == 0 { return tr("Vocabulary goal reached", "已完成词汇目标") }
    if !p.end.isEmpty {
      let later = Day.distance(today, p.end)
      let left = max(0, remaining - max(0, dailyLimit - learned))
      if later <= 0 && left > 0 {
        return tr("\(left) words beyond the deadline", "截止日后仍剩 \(left) 词")
      }
      if later > 0 && postponed > 0 {
        return tr(
          "From tomorrow · \((left+later-1)/later) words/day", "明天起每天需学 \((left+later-1)/later) 词")
      }
      return tr("Target date · ", "目标日期 · ") + p.end
    }
    let later = max(0, remaining - max(0, dailyLimit - learned))
    return tr("At \(p.daily)/day · finish ", "按每天 \(p.daily) 个词预计完成 ")
      + Day.add(today, (later + p.daily - 1) / max(p.daily, 1))
  }
  var sourceEstimate: String? {
    guard let mix = learner.mix(today), mix.share < 100, !mix.fallback.isEmpty, quota > 0 else {
      return nil
    }
    let main = Set(listMembers(mix.primary).map(\.id))
    let left = groupPool(mix.fallback).filter {
      $0.isTerm && !main.contains($0.id) && first[$0.id] == nil && !learner.known.contains($0.id)
    }.count
    let name = listName(mix.fallback)
    let perDay = quota - (quota * mix.share + 50) / 100
    let slots = max(0, dailyLimit - learned)
    let done = todayWords.filter { main.contains($0.id) }.count
    let count = min(left, max(0, slots - max(0, ((learned + slots) * mix.share + 50) / 100 - done)))
    let remaining = max(0, left - count)
    let splitDays = mix.until.map { max(0, Day.distance(today, $0) - 1) } ?? 100000
    let shared = min(remaining, splitDays * perDay)
    let days =
      (shared + max(1, perDay) - 1) / max(1, perDay) + (remaining - shared + quota - 1) / quota
    let summary =
      name + tr(" · \(left) remaining · \(count) today", " · 剩 \(left) 个 · 今天 \(count) 个")
    if left == 0 || (mix.until == nil && perDay == 0) { return summary }
    return summary + tr("\nAt this mix, estimated finish ", "\n按当前比例预计完成 ") + Day.add(today, days)
  }
  var todayReceipt: String {
    let p = data.plan
    let line = tr("Next round · ", "下一轮 · ") + distribution
    let dueText = tr("Due \(due.count) · Goal \(p.total)", "到期 \(due.count) · 总目标 \(p.total)")
    return [line, dueText, pace, sourceEstimate].compactMap { $0 }.joined(separator: "\n")
  }
  func markWord(_ e: DictionaryEntry, sentence: String, known: Bool, automatic: Bool = false) {
    var a = data
    var state = learner
    let existing = terms[e.word.key]
    let id = existing ?? UUID().uuidString
    guard !e.word.clean.isEmpty, first[id] == nil,
      !automatic || (!state.known.contains(id) && !state.encountered.contains(id))
    else { return }
    if existing == nil {
      let m = Material(
        id: id, kind: .word, title: e.word, body: e.zh.clean.isEmpty ? e.word : e.zh,
        example: sentence, topic: "From reading", credit: "Dictionary")
      guard (try? m.validate()) != nil else { return }
      a.materials.insert(m, at: 0)
    }
    state.encountered.removeAll { $0 == id }
    if known {
      state.known.insert(id)
    } else {
      state.known.remove(id)
      state.encountered.append(id)
    }
    a.learner = state
    a.revision += 1
    save(a, library: existing == nil)
  }
  func stageResult(_ batch: Batch, fromAgent: Bool, record: Message? = nil) -> Bool {
    guard let op = batch.change, op.day == today, fromAgent || data.pending == nil,
      op.day == Day.key() || testingCalendar,
      batch.revision == data.revision, !op.confirm || (fromAgent && data.pending == batch),
      !fromAgent || data.pending == batch, !op.operations.isEmpty
    else {
      error = tr("This request expired. Ask again.", "请求已过期，请重新发送。")
      return false
    }
    do { try validate(batch, generated: true) } catch {
      self.error = error.localizedDescription
      return false
    }
    var a = data
    a.revision += 1
    a.undo = Undo(
      revision: a.revision, materials: a.materials, plan: a.plan, answers: a.answers,
      completed: a.completed,
      ids: (op.members + batch.items.filter { !$0.isTerm }.map(\.id)).reduce(into: [String]()) {
        if !$0.contains($1) { $0.append($1) }
      },
      lists: a.lists, backup: StudyBackup(state: a.learner, course: a.course, day: today))
    if let plan = batch.plan { a.plan = plan }
    a.lists = op.lists
    a.learner = op.state
    a.materials =
      batch.items + a.materials.filter { old in !batch.items.contains { $0.id == old.id } }
    if var c = a.course {
      if op.shift {
        guard let current = c.current, current.step == 0, c.pending == nil else { return false }
        c.schedule(today, skip: true)
      }
      if let minutes = op.state.budget(today) {
        if c.specialDay != today { c.topic = "" }
        c.specialDay = today
        c.minutes = minutes
      }
      c.plan.interest = a.plan.interest
      c.plan.level = a.plan.level
      a.course = c
    }
    if let record { a.messages.append(record) }
    if fromAgent {
      if let i = a.messages.indices.last, a.messages[i].user == false, a.messages[i].tools != nil {
        a.messages.removeLast()
      }
      a.messages.append(
        Message(
          user: false, text: tr("Applied · ", "已应用 · ") + op.notice.joined(separator: "\n"),
          localOnly: true, tools: op.operations))
    }
    a.lastApplied = batch.id
    a.pending = nil
    return save(a, library: true)
  }
  func syncProfile(_ a: inout Archive) {
    if var c = a.course {
      c.plan.level = a.plan.level
      c.plan.interest = a.plan.interest
      a.course = c
    }
  }
}
extension Store {
  func stopFeed() {
    feedToken = UUID()
    feedJob?.cancel()
    feedJob = nil
    feedBusy = false
    feedError = ""
  }
  func followDaily(_ enabled: Bool) {
    stopFeed()
    var state = learner
    state.watch = enabled ? data.plan.interest.clean : nil
    if edit({ $0.learner = state }) && enabled { refreshTopic() }
  }
  func refreshTopic(retry: Bool = false) {
    guard ready, let topic = learner.watch, !topic.isEmpty, topic == data.plan.interest.clean,
      learner.refreshed != today, feedJob == nil, feedError.isEmpty || retry
    else { return }
    guard data.pending == nil, agent.status.isEmpty, round == nil, coachJob == nil else {
      feedError = tr("Finish your current task before refreshing.", "请先完成当前任务再刷新。")
      return
    }
    let token = UUID()
    feedToken = token
    feedBusy = true
    feedError = ""
    let engine = StudyTools(
      self, "Create a lesson about " + topic, search: true, keywords: topic, client: tutor.client)
    let kind =
      Day.calendar.component(.day, from: Day.date(today) ?? Date()).isMultiple(of: 2)
      ? "reading" : "listening"
    feedJob = Task {
      defer {
        if feedToken == token {
          feedJob = nil
          feedBusy = false
        }
      }
      do {
        try await engine.fetch(topic)
        try engine.check()
        _ = try await engine.stage(
          "make_material",
          [
            "kind": kind,
            "instructions": "Use only the provided sources to teach useful English about " + topic,
          ])
        guard feedToken == token, data.pending == nil, agent.status.isEmpty, round == nil else {
          throw engine.blocked
        }
        engine.op.state.refreshed = today
        let result = engine.finish("", true)
        guard let batch = result.batch, stageResult(batch, fromAgent: false, record: result.message)
        else { throw engine.blocked }
      } catch { if token == feedToken { feedError = error.localizedDescription } }
    }
  }
}
extension Store {
  func prepareDailyMaterials() {
    let day = today
    Task {
      await coachJob?.value
      guard day == today else { return }
      refreshTopic()
      await feedJob?.value
      if day == today { restock() }
    }
  }
  func stopRefill() {
    refillToken = UUID()
    refillJob?.cancel()
    refillJob = nil
    refilling = false
    refillError = ""
  }
  func refillConsent(_ enabled: Bool) {
    guard learner.mix(today) != nil else { return }
    stopRefill()
    if edit({ $0.learner?.blend?.keepStocked = enabled }) && enabled { restock() }
  }
  struct Refill: Decodable {
    struct Row: Decodable { let english: String, chinese: String, example: String }
    let words: [Row]
  }
  func restock(retry: Bool = false) {
    guard ready, let mix = learner.mix(today), mix.keepStocked == true, mix.lastRefill != today,
      refillJob == nil, refillError.isEmpty || retry,
      first.count < data.plan.total,
      extraFocus.count < min(10, max(1, (quota * mix.share + 50) / 100))
    else { return }
    guard data.pending == nil, agent.status.isEmpty, round == nil, coachJob == nil, feedJob == nil
    else {
      refillError = tr("Finish your current activity first.", "请先完成当前任务。")
      return
    }
    let name = listName(mix.primary)
    let engine = StudyTools(self, "Add more words to my current list", client: tutor.client)
    let existing = listMembers(mix.primary).suffix(60).map { $0.title }
    let token = UUID()
    refillToken = token
    refilling = true
    refillError = ""
    refillJob = Task {
      defer {
        if token == refillToken {
          refillJob = nil
          refilling = false
        }
      }
      do {
        let packet: Refill = try await tutor.ask(
          "More vocabulary",
          "Return JSON {\"words\":[{\"english\":\"term\",\"chinese\":\"meaning in Chinese\",\"example\":\"natural English example\"}]}. Generate 15 different useful English terms or phrases on this topic outside the supplied list. Do not repeat terms.",
          ["topic": name, "level": data.plan.level, "exclude": existing]
        ) { (10...20).contains($0.words.count) }
        try engine.check()
        let rows = packet.words.map {
          ["english": $0.english, "chinese": $0.chinese, "example": $0.example] as JSON
        }
        _ = try await engine.stage("add_vocabulary", ["topic": name, "words": rows])
        engine.op.state.blend?.lastRefill = today
        let result = engine.finish("", true)
        guard refillToken == token, agent.status.isEmpty, round == nil, let batch = result.batch,
          stageResult(batch, fromAgent: false, record: result.message)
        else { throw engine.blocked }
      } catch { if token == refillToken { refillError = error.localizedDescription } }
    }
  }
}
