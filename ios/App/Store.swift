import Foundation
import SwiftUI

@MainActor final class Store: ObservableObject {
  @Published private(set) var data = Archive()
  @Published var error: String?
  @Published var coachBusy = ""
  @Published var coachError = ""
  @Published var proposal: Outline?
  @Published var refilling = false
  @Published var refillError = ""
  var refillJob: Task<Void, Never>?
  var refillToken = UUID()
  @Published var feedBusy = false
  @Published var feedError = ""
  var feedJob: Task<Void, Never>?
  var feedToken = UUID()
  var tutor = Tutor()
  var coachJob: Task<Void, Never>?
  var coachToken = UUID()
  #if DEBUG
    var testingCalendar = false
  #else
    let testingCalendar = false
  #endif
  @Published var today = Day.key()
  @Published var ready = false
  @Published var activeTab = 0
  @Published var round: Round?
  @Published var agent = AgentSession()
  private(set) var base = [Material](), index = [String: Material](), terms = [String: String](),
    groups = [String: [String]]()
  private(set) var catalog = [Material]()
  private(set) var first = [String: String]()
  private(set) var locked = false
  let file: URL
  init(file: URL? = nil) {
    self.file = file ?? URL.applicationSupportDirectory.appendingPathComponent("practice.json")
  }
  nonisolated static func resource(_ name: String) -> URL {
    Bundle.main.bundleURL.appendingPathComponent("Generated").appendingPathComponent(name)
  }
  func start() async {
    if ready { return }
    do {
      let path = Self.resource("library.json")
      let library = try await Task.detached(priority: .userInitiated) {
        try JSONDecoder().decode(Library.self, from: Data(contentsOf: path))
      }.value
      base = library.items
      groups = library.groups
      if FileManager.default.fileExists(atPath: file.path) {
        data = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
      }
      #if DEBUG
        let flags = ProcessInfo.processInfo.arguments
        if flags.contains("-ui-testing") && flags.contains("-tool-fixture") {
          tutor = Tutor(client: CourseFixtures.actions)
        }
        if flags.contains("-ui-testing") && flags.contains("-fixture-course") {
          tutor = Tutor(client: CourseFixtures.client)
          if flags.contains("-recall-day") { data.course = CourseFixtures.yesterday(today) }
        }
      #endif
      if let c = data.course {
        if data.plan.interest.isEmpty { data.plan.interest = c.plan.interest }
        var copy = data
        syncProfile(&copy)
        data = copy
      }
      rebuild()
      ready = true
    } catch {
      locked = true
      self.error =
        tr("Unable to open the library. Your data was left untouched.", "无法读取书库，原始数据已保留。") + " "
        + error.localizedDescription
    }
  }
  func rebuild() {
    let ids = Set(data.materials.map(\.id))
    catalog = data.materials + base.filter { !ids.contains($0.id) }
    index = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    terms = [:]
    for m in catalog where m.isTerm { if terms[m.title.key] == nil { terms[m.title.key] = m.id } }
    first = [:]
    for a in data.attempts where index[a.item]?.isTerm == true {
      first[a.item] = min(a.day, first[a.item] ?? a.day)
    }
  }
  @discardableResult func save(_ archive: Archive, library: Bool = false) -> Bool {
    var next = archive
    if let watch = next.learner?.watch, watch != next.plan.interest.clean {
      next.learner?.watch = nil
      next.learner?.refreshed = nil
    }
    guard !locked else { return false }
    do {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
      if data.plan.interest != next.plan.interest { stopFeed() }
      if data.learner?.blend?.primary != next.learner?.blend?.primary { stopRefill() }
      data = next
      if library { rebuild() }
      return true
    } catch {
      self.error = tr("Could not save. Please check available storage.", "无法保存，请检查可用空间。")
      return false
    }
  }
  @discardableResult func edit(_ change: (inout Archive) -> Void) -> Bool {
    var next = data
    change(&next)
    next.revision += 1
    syncProfile(&next)
    return save(next)
  }
  func bookmark(_ m: Material) {
    edit { if !$0.saved.insert(m.id).inserted { $0.saved.remove(m.id) } }
  }
  var due: [TaskCard] {
    data.memory.values.filter { $0.due <= today }.sorted { ($0.due, $0.item) < ($1.due, $1.item) }
      .compactMap { r in
        guard let m = index[r.item] else { return nil }
        return TaskCard(item: m, mode: r.mode.supports(m) ? r.mode : .recall, scheduledMode: r.mode)
      }
  }
  var learned: Int { first.values.filter { $0 == today }.count }
  var quota: Int { data.plan.quota(first.count - learned, day: today) }
  var weakIDs: Set<String> { Set(data.memory.values.filter { $0.rating < 3 }.map(\.item)) }
  var canImport: Bool {
    (data.learner?.encountered.isEmpty ?? true) && data.course == nil && data.imported != true
      && data.messages.isEmpty && data.attempts.isEmpty
      && data.memory.isEmpty
      && data.materials.isEmpty && data.notes.isEmpty && data.saved.isEmpty
      && data.completed.isEmpty && data.answers.isEmpty && data.undo == nil && data.pending == nil
  }
  var todayWords: [Material] {
    var seen = Set<String>()
    return data.attempts.reversed().compactMap { a in
      guard first[a.item] == today, seen.insert(a.item).inserted else { return nil }
      return index[a.item]
    }
  }
  func notebook(_ items: [Material]) -> [TaskCard] {
    let weak = Dictionary(grouping: data.memory.values.filter { $0.rating < 3 }, by: \.item)
    return items.filter { $0.kind == .word }.flatMap { m -> [TaskCard] in
      guard let issues = weak[m.id] else { return [TaskCard(item: m, mode: .meaning)] }
      return issues.sorted { $0.mode.rawValue < $1.mode.rawValue }.map {
        TaskCard(item: m, mode: $0.mode.supports(m) ? $0.mode : .recall, scheduledMode: $0.mode)
      }
    }
  }
  var goalTopics: [String] {
    let goal = data.plan.goal.key
    guard !goal.isEmpty else { return [] }
    let phrases: [([String], String)] = [
      (["面试", "interview"], "interviews"),
      (["职场", "工作", "会议", "business", "workplace", "meeting"], "business"),
      (["出差", "旅游", "旅行", "travel"], "travel"),
      (["考试", "雅思", "托福", "ielts", "toefl", "exam"], "exam practice"),
      (["介绍产品", "介绍自己的产品", "展示产品", "explain my product", "product demo", "产品演示"], "developer gtm"),
      (["开发者", "developer"], "developer conversations"), (["人工智能", "大模型", "llm"], "ai"),
      (["口语", "日常", "speak", "conversation"], "conversations"),
      (["篮球", "basketball"], "basketball"),
      (["音乐", "music"], "music"), (["健身", "fitness"], "fitness"),
      (["赛车", "formula one", "f1"], "f1"),
    ]
    let found = phrases.compactMap { words, topic in
      words.contains(where: { goal.contains($0) }) ? topic : nil
    }
    return found.isEmpty ? [goal] : found
  }
  var interests: [String] {
    let topics = data.plan.interest.key.components(
      separatedBy: CharacterSet(charactersIn: ",，、/;；")
    ).map(
      \.clean
    ).filter { !$0.isEmpty }
    return goalTopics + topics
  }
  func matches(_ m: Material, _ topics: [String], topicOnly: Bool = false) -> Bool {
    guard !topics.isEmpty else { return false }
    let label = (m.topic ?? "").lowercased()
    return topics.contains { t in
      let tech = ["ai", "人工智能"].contains(t)
      if tech
        && [
          "agents and reasoning", "models and methods", "agent evals", "browser use",
          "neural networks", "browser agents", "agent evaluation", "developer gtm", "agent basics",
          "language and retrieval", "training and evaluation",
        ].contains(label)
      {
        return true
      }
      let key =
        [
          "篮球": "basketball", "健身": "fitness", "音乐": "music", "人工智能": "ai", "体育": "sports",
          "面试": "interviews", "职场": "business", "工作": "at work", "旅游": "travel", "旅行": "travel",
          "开发者": "developer", "口语": "conversations", "软件": "software", "教育": "education",
          "赛车": "f1",
        ][t] ?? t
      func hasTopic(_ text: String) -> Bool {
        guard text.localizedCaseInsensitiveContains(key) else { return false }
        if key.count > 3 || !key.allSatisfy({ $0.isASCII }) { return true }
        return text.lowercased().split { !$0.isLetter && !$0.isNumber }.contains(Substring(key))
      }
      return hasTopic(label)
        || (!topicOnly && (hasTopic(m.title) || (m.kind != .word && hasTopic(m.body))))
    }
  }
  func pick(_ kind: Kind) -> Material? {
    let topics = interests
    let all = catalog.filter { $0.kind == kind }
    let unread = all.filter { !data.completed.contains($0.id) }
    let goals = goalTopics
    if let specific = unread.first(where: {
      $0.topic?.key == data.plan.interest.key && !data.plan.interest.clean.isEmpty
    }) {
      return specific
    }
    return unread.first { matches($0, goals, topicOnly: true) } ?? unread.first {
      matches($0, topics, topicOnly: true)
    } ?? unread.first {
      matches($0, topics)
    } ?? unread.first ?? all.first
  }
  func listMembers(_ key: String) -> [Material] {
    (data.lists?[String(key.dropFirst(5))] ?? []).compactMap { index[$0] }
  }
  var newCards: [TaskCard] { schedule.cards }
  func newCards(in list: String) -> [TaskCard] {
    let limit = max(0, min(10, quota - learned))
    guard limit > 0 else { return [] }
    let topics = interests
    let pool: [Material]
    if list.hasPrefix("list/") {
      pool = listMembers(list)
    } else if let group = groups[list] {
      pool = group.compactMap { terms[$0.key].flatMap { index[$0] } }
    } else if list == "personal" {
      pool = data.materials
    } else {
      pool = catalog
    }
    let known = learner.known
    let candidates = pool.lazy.filter {
      $0.isTerm && self.first[$0.id] == nil && !known.contains($0.id)
    }
    var chosen = [TaskCard]()
    var seen = Set<String>()
    func add(_ m: Material) {
      if seen.insert(m.id).inserted { chosen.append(TaskCard(item: m, mode: .meaning)) }
    }
    if !topics.isEmpty && list.isEmpty {
      let goals = goalTopics
      if !goals.isEmpty {
        for m in candidates where matches(m, goals, topicOnly: true) {
          add(m)
          if chosen.count == max(1, limit / 2) { break }
        }
      }
      if chosen.count >= limit { return chosen }
      for m in candidates where matches(m, topics) {
        add(m)
        if chosen.count == limit { return chosen }
      }
    }
    if chosen.count >= limit { return chosen }
    for m in candidates {
      add(m)
      if chosen.count == limit { break }
    }
    return chosen
  }
  func startRound(_ cards: [TaskCard]) {
    if cards.isEmpty {
      error = tr("No matching exercises. Try another group.", "没有匹配的练习，请更换范围。")
      return
    }
    round = Round(cards: Array(cards.prefix(10)), remaining: Array(cards.dropFirst(10)))
  }
  func project(_ card: TaskCard, _ rating: Int) -> Memory {
    Memory.project(card.item.id, card.skill, today, rating, data.memory[card.id])
  }
  func record(
    _ card: TaskCard, _ rating: Int, question: String, response: String?, answer: String,
    correct: Bool?
  ) -> Bool {
    let m = card.item
    guard m == index[m.id] else {
      error = tr("This material changed. Reopen the exercise.", "材料已更改，请重新打开练习。")
      return false
    }
    let memory = project(card, rating)
    let ok = edit {
      $0.learner?.encountered.removeAll { $0 == m.id }
      $0.memory[card.id] = memory
      $0.attempts.append(
        Attempt(
          item: m.id, day: today, mode: card.mode, rating: rating, title: m.title,
          question: question, response: response, answer: answer, correct: correct))
    }
    if ok && m.isTerm && first[m.id] == nil { first[m.id] = today }
    return ok
  }
  func validate(_ batch: Batch, generated: Bool) throws {
    guard batch.revision == data.revision,
      !batch.items.isEmpty || batch.plan != nil || batch.change != nil,
      batch.items.count <= 40, batch.plan?.valid != false,
      Set(batch.items.map(\.id)).count == batch.items.count
    else {
      throw Problem(tr("The plan or library changed. Request a fresh draft.", "计划或书库已有变动，请重新生成草稿。"))
    }
    var names = Set<String>()
    for m in batch.items {
      try m.validate(generated: generated)
      if let old = index[m.id],
        old.kind != m.kind || (old.kind == .word && old.title.key != m.title.key)
      {
        throw Problem(tr("Cannot change an existing word’s identity.", "无法把已有词条替换成另一个词。"))
      }
      guard names.insert(m.kind.rawValue + "/" + m.title.key).inserted else {
        throw Problem(tr("Duplicate in draft.", "草稿存在重复内容。"))
      }
      if m.isTerm, let same = terms[m.title.key], same != m.id {
        throw Problem(
          tr("Already in your vocabulary. Edit the existing entry.", "词库中已有此词，请编辑原词条。") + " "
            + m.title)
      }
      if m.kind != .word,
        catalog.contains(where: {
          $0.kind == m.kind && $0.title.key == m.title.key && $0.id != m.id
        })
      {
        throw Problem(tr("That title already exists.", "标题已存在。"))
      }
    }
  }
  @discardableResult func apply(_ batch: Batch, fromAgent: Bool) -> Bool {
    if batch.change != nil { return stageResult(batch, fromAgent: fromAgent) }
    guard !fromAgent || data.pending == batch else { return false }
    do { try validate(batch, generated: fromAgent) } catch {
      self.error = error.localizedDescription
      return false
    }
    var next = data
    next.revision += 1
    if fromAgent {
      next.undo = Undo(
        revision: next.revision, materials: data.materials, plan: data.plan, answers: data.answers,
        completed: data.completed, ids: batch.items.map(\.id), lists: data.lists)
      let words = batch.items.filter { $0.kind == .word }
      if words.count > 1, let first = words.first {
        let label = String(
          (first.topic?.clean.isEmpty == false ? first.topic! : first.title).prefix(80))
        if next.lists == nil { next.lists = [:] }
        var name = label
        var n = 1
        while next.lists?[name] != nil {
          n += 1
          name = label + " " + String(n)
        }
        next.lists?[name] = words.map(\.id)
      }
      next.pending = nil
      next.lastApplied = batch.id
    }
    if let p = batch.plan {
      next.plan = p
      syncProfile(&next)
    }
    for m in batch.items where m.kind != .word {
      if let old = index[m.id], old.body != m.body || old.quiz != m.quiz {
        next.answers.removeValue(forKey: m.id)
        next.completed.remove(m.id)
      }
    }
    next.materials =
      batch.items + next.materials.filter { old in !batch.items.contains { $0.id == old.id } }
    return save(next, library: true)
  }
  func undo() {
    guard let u = data.undo, u.revision == data.revision, u.backup == nil || u.backup?.day == today
    else {
      error = tr(
        "New activity since this change. Undo is disabled to protect your work.",
        "此后已有新的学习记录或编辑，为保护数据无法撤销。")
      return
    }
    var next = data
    if let b = u.backup {
      next.course = b.course
      next.learner = b.state
      next.messages.append(
        Message(
          user: false, text: tr("Undone. Your previous plan is back.", "已撤销，已恢复之前的安排。"),
          localOnly: true))
    }
    next.materials = u.materials
    next.lists = u.lists
    next.plan = u.plan
    next.answers = u.answers
    next.completed = u.completed
    next.undo = nil
    next.revision += 1
    next.lastApplied = nil
    _ = save(next, library: true)
  }
  func importStudy(_ raw: Data) throws {
    guard canImport, raw.count <= 25_000_000
    else {
      throw Problem(tr("Import is available only before your first activity.", "只能在首次学习前导入。"))
    }
    var a = try JSONDecoder().decode(Archive.self, from: raw)
    let bad = Problem(tr("Invalid study file. Nothing was imported.", "学习文件无效，未导入。"))
    guard a.learner == nil, a.course == nil, a.plan.valid, a.pending == nil, a.undo == nil,
      a.messages.isEmpty,
      a.revision == 1,
      Set(a.materials.map(\.id)).count == a.materials.count
    else { throw bad }
    var ids = index
    for m in a.materials {
      try m.validate()
      if let old = ids[m.id] {
        guard m.kind == old.kind, m.kind != .word || m.title.key == old.title.key else { throw bad }
      } else if m.isTerm, terms[m.title.key] != nil {
        throw bad
      }
      ids[m.id] = m
    }
    for (k, r) in a.memory {
      guard ids[r.item] != nil, k == Memory.key(r.item, r.mode), Day.date(r.due) != nil,
        (1...3).contains(r.rating),
        [r.state, r.prior].compactMap({ $0 }).allSatisfy({
          (0.001...1e9).contains($0.s) && (1...10).contains($0.d) && Day.date($0.day) != nil
        })
      else { throw bad }
    }
    guard
      a.attempts.allSatisfy({
        ids[$0.item] != nil && (1...3).contains($0.rating) && Day.date($0.day) != nil
      }), Set(a.attempts.map(\.id)).count == a.attempts.count
    else { throw bad }
    for (k, values) in a.answers {
      guard let qs = ids[k]?.quiz, values.count <= qs.count,
        values.allSatisfy({ (0...2).contains($0) })
      else { throw bad }
    }
    guard
      (a.lists ?? [:]).values.allSatisfy({ group in
        !group.isEmpty && group.allSatisfy { ids[$0]?.kind == .word }
      }),
      (a.exerciseDays ?? [:]).allSatisfy({
        Day.date($0.key) != nil && (0...100000).contains($0.value)
      }),
      a.saved.allSatisfy({ ids[$0] != nil }), a.notes.keys.allSatisfy({ ids[$0] != nil }),
      a.completed.allSatisfy({ ids[$0] != nil })
    else { throw bad }
    // An export's revision describes the file format. Never reuse it as a local change token.
    a.revision = data.revision + 1
    a.imported = true
    if !save(a, library: true) { throw bad }
  }
}
