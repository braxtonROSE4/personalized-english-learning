import Foundation
import SwiftUI

@MainActor final class Store: ObservableObject {
  @Published private(set) var data = Archive()
  @Published var error: String?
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
  @discardableResult func save(_ next: Archive, library: Bool = false) -> Bool {
    guard !locked else { return false }
    do {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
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
  var newCards: [TaskCard] {
    let limit = max(0, min(10, quota - learned))
    return catalog.lazy.filter { $0.isTerm && self.first[$0.id] == nil }.prefix(limit).map {
      TaskCard(item: $0, mode: .meaning)
    }
  }
  func startRound(_ cards: [TaskCard]) {
    if cards.isEmpty {
      error = tr("No matching exercises. Try another group.", "没有匹配的练习，请更换范围。")
      return
    }
    round = Round(cards: Array(cards.prefix(10)))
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
    guard batch.revision == data.revision, !batch.items.isEmpty || batch.plan != nil,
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
        completed: data.completed, ids: batch.items.map(\.id))
      next.pending = nil
      next.lastApplied = batch.id
    }
    if let p = batch.plan { next.plan = p }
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
    guard let u = data.undo, u.revision == data.revision else {
      error = tr(
        "New activity since this change. Undo is disabled to protect your work.",
        "此后已有新的学习记录或编辑，为保护数据无法撤销。")
      return
    }
    var next = data
    next.materials = u.materials
    next.plan = u.plan
    next.answers = u.answers
    next.completed = u.completed
    next.undo = nil
    next.revision += 1
    next.lastApplied = nil
    _ = save(next, library: true)
  }
  func importStudy(_ raw: Data) throws {
    guard data.revision == 0, data.messages.isEmpty, data.attempts.isEmpty, raw.count <= 25_000_000
    else {
      throw Problem(tr("Import is available only before your first activity.", "只能在首次学习前导入。"))
    }
    let a = try JSONDecoder().decode(Archive.self, from: raw)
    let bad = Problem(tr("Invalid study file. Nothing was imported.", "学习文件无效，未导入。"))
    guard a.plan.valid, a.pending == nil, a.undo == nil, a.messages.isEmpty, a.revision == 1,
      Set(a.materials.map(\.id)).count == a.materials.count
    else { throw bad }
    var ids = index
    for m in a.materials {
      try m.validate()
      guard ids[m.id] == nil else { throw bad }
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
    guard a.saved.allSatisfy({ ids[$0] != nil }), a.notes.keys.allSatisfy({ ids[$0] != nil }),
      a.completed.allSatisfy({ ids[$0] != nil })
    else { throw bad }
    if !save(a, library: true) { throw bad }
  }
}
