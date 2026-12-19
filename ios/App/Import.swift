import SwiftUI
import UniformTypeIdentifiers

struct LessonFile: Identifiable {
  let id = UUID()
  var name: String
  var entries: [Material]
  var revision: Int
  struct Vocabulary: Decodable {
    var name: String
    struct Entry: Decodable { var word: String, meaning: String, example: String? }
    var words: [Entry]
  }
  struct Article: Decodable { var title: String, body: String, topic: String?, hint: String? }
  init(raw: Data, filename: String, revision: Int, kind: Kind) throws {
    let invalid = Problem(
      tr("Check the file format, title, and content. Nothing was imported.", "请检查文件格式、标题和内容。本次未导入。")
    )
    self.revision = revision
    guard raw.count <= 2_000_000 else { throw invalid }
    let decoder = JSONDecoder()
    if let list = try? decoder.decode(Vocabulary.self, from: raw) {
      name = list.name.clean
      entries = list.words.map {
        Material(
          kind: .word, title: $0.word.clean, body: $0.meaning.clean, example: $0.example,
          topic: list.name.clean)
      }
    } else if let a = try? decoder.decode(Article.self, from: raw) {
      name = a.title.clean
      entries = [
        Material(
          kind: kind == .listening ? .listening : .reading, title: a.title.clean,
          body: a.body.clean, hint: a.hint, topic: a.topic)
      ]
    } else if !filename.lowercased().hasSuffix(".json"),
      let text = String(data: raw, encoding: .utf8)
    {
      let parts = text.clean.split(separator: "\n", maxSplits: 1).map(String.init)
      guard parts.count == 2, parts[0].hasPrefix("# ") else { throw invalid }
      name = String(parts[0].dropFirst(2)).clean
      entries = [
        Material(
          kind: kind == .listening ? .listening : .reading, title: name, body: parts[1].clean)
      ]
    } else {
      throw invalid
    }
    guard !name.isEmpty, name.count <= 240, (1...2000).contains(entries.count),
      Set(entries.map { $0.title.key }).count == entries.count
    else { throw invalid }
    for m in entries { try m.validate() }
  }
}
extension Store {
  func importLessons(_ lesson: LessonFile) throws {
    guard lesson.revision == data.revision else {
      throw Problem(tr("Reopen the file after library changes.", "书库已变化，请重新打开文件。"))
    }
    if lesson.entries.first?.kind != .word {
      let b = Batch(revision: data.revision, items: lesson.entries)
      try validate(b, generated: false)
      guard apply(b, fromAgent: false) else { throw Problem(error ?? "") }
      return
    }
    guard data.lists?[lesson.name] == nil else {
      throw Problem(tr("A list with this name already exists.", "已存在同名词库。"))
    }
    var next = data
    let ids = lesson.entries.map { m -> String in
      if let existing = terms[m.title.key] { return existing }
      next.materials.append(m)
      return m.id
    }
    if next.lists == nil { next.lists = [:] }
    next.lists?[lesson.name] = ids
    next.revision += 1
    if !save(next, library: true) { throw Problem(error ?? "") }
  }
}
struct FileLessonView: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let lesson: LessonFile
  @State var message = ""
  var body: some View {
    NavigationStack {
      List {
        if lesson.entries.first?.kind == .word {
          Text(
            tr(
              "Existing words keep their meanings and study history. Choose this list in Practice.",
              "已有词条保留原释义和学习记录。导入后可在练习页选择这个词库。")
          ).font(.subheadline)
        }
        if !message.isEmpty { Text(message).foregroundStyle(.red) }
        ForEach(lesson.entries) { m in
          VStack(alignment: .leading, spacing: 7) {
            Text(m.title).font(.book(.headline))
            if m.kind == .word, let id = s.terms[m.title.key], let original = s.index[id] {
              Text(tr("Already saved", "已有词条")).font(.caption).foregroundStyle(.secondary)
              Text(original.definition)
            } else {
              Text(m.body)
              if let ex = m.example { Text(ex).font(.subheadline) }
            }
          }
        }
      }.navigationTitle(lesson.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "取消")) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(tr("Import", "导入")) {
              do {
                try s.importLessons(lesson)
                dismiss()
              } catch { message = error.localizedDescription }
            }
          }
        }
    }
  }
}
