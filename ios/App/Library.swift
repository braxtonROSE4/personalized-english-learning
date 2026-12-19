import SQLite3
import SwiftUI
import UniformTypeIdentifiers

struct Shelf: View {
  @EnvironmentObject var s: Store
  @State var section = 0
  @State var query = ""
  @State var adding = false
  @State var file = false
  @State var review: LessonFile?
  @State var filter = 0
  var matches: [Material] {
    let weak = s.weakIDs
    return s.catalog.filter { m in
      let ok: Bool
      switch section {
      case 0: ok = m.kind == .reading
      case 1: ok = m.kind == .listening
      case 2: ok = m.kind == .word
      default:
        switch filter {
        case 1: ok = s.data.saved.contains(m.id)
        case 2: ok = weak.contains(m.id)
        case 3: ok = s.data.notes[m.id] != nil
        default:
          ok = weak.contains(m.id) || s.data.saved.contains(m.id) || s.data.notes[m.id] != nil
        }
      }
      return ok
        && (query.isEmpty || m.title.localizedCaseInsensitiveContains(query)
          || m.body.localizedCaseInsensitiveContains(query)
          || (s.data.notes[m.id] ?? "").localizedCaseInsensitiveContains(query))
    }
  }
  @State var count = 60
  var body: some View {
    let items = matches
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        PageHeader(tr("Library", "书库"), tr("Your collection", "学习资料")) {
          NavigationLink {
            DictionaryView()
          } label: {
            Image(systemName: "magnifyingglass").iconButton()
          }.accessibilityLabel(tr("Dictionary", "词典")).accessibilityIdentifier("dictionary")
          Menu {
            Button(tr("Write a new entry", "手动添加")) { adding = true }
            Button(tr("Import a word list (JSON)", "导入词库（JSON）")) { file = true }
            Button(
              section == 1
                ? tr("Import listening (MD or JSON)", "导入听力（MD 或 JSON）")
                : tr("Import reading (MD or JSON)", "导入阅读（MD 或 JSON）")
            ) { file = true }
            Button(tr("Create with Agent", "请 Agent 创建")) { s.activeTab = 3 }
          } label: {
            Image(systemName: "plus").iconButton()
          }.accessibilityLabel(tr("Add", "添加")).accessibilityIdentifier("add")
        }
        TutorBar(
          request: tr("Create a lesson about ", "请帮我生成一份练习，话题是"),
          label: tr("Create a lesson", "制作学习材料"))
        Picker("", selection: $section) {
          Text(tr("Read", "阅读")).tag(0)
          Text(tr("Listen", "听力")).tag(1)
          Text(tr("Words", "词汇")).tag(2)
          Text(tr("Notes", "笔记")).tag(3)
        }.pickerStyle(.segmented)
        HStack {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField(
            tr(
              items.count == 1 ? "Search 1 entry" : "Search \(items.count) entries",
              "搜索 \(items.count) 条内容"), text: $query
          )
          .autocorrectionDisabled()
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
          }
        }.padding(13).background(Color.sheet, in: RoundedRectangle(cornerRadius: 15))
        if section == 3 {
          Picker(tr("Filter notebook", "筛选笔记本"), selection: $filter) {
            Text(tr("All entries", "全部内容")).tag(0)
            Text(tr("Bookmarks", "已收藏")).tag(1)
            Text(tr("To revisit", "错题")).tag(2)
            Text(tr("With notes", "有笔记")).tag(3)
          }.pickerStyle(.menu)
          if items.contains(where: { $0.kind == .word }) {
            Button(tr("Practise notebook", "练习笔记本")) {
              s.startRound(
                s.notebook(items))
            }.buttonStyle(Primary())
          }
        }
        if items.isEmpty {
          ContentUnavailableView(
            tr("No matches", "暂无匹配内容"), systemImage: "books.vertical",
            description: Text(tr("Try a different search or add a lesson.", "更换关键词或添加材料。")))
        }
        LazyVStack(spacing: 12) {
          ForEach(items.prefix(count)) { m in
            NavigationLink {
              MaterialView(item: m)
            } label: {
              VStack(alignment: .leading, spacing: 9) {
                if m.kind != .word {
                  HStack {
                    Label(m.topic ?? m.kind.label, systemImage: m.kind.icon).lineLimit(1)
                    Spacer()
                    if s.data.completed.contains(m.id) {
                      Image(systemName: "checkmark.circle.fill")
                    } else {
                      Text(
                        tr(
                          m.body.split(whereSeparator: \.isWhitespace).count == 1
                            ? "1 word"
                            : "\(m.body.split(whereSeparator: \.isWhitespace).count) words",
                          "\(m.body.split(whereSeparator: \.isWhitespace).count) 词"))
                    }
                  }.font(.caption.weight(.semibold)).foregroundStyle(Color.sea)
                }
                Text(m.title).font(.book(m.kind == .word ? .title3 : .title2))
                if m.kind != .listening {
                  Text(m.body).lineLimit(2).font(.subheadline).foregroundStyle(.secondary)
                }
                if let note = s.data.notes[m.id] {
                  Text(note).font(.subheadline).foregroundStyle(Color.sea)
                }
                if let qs = m.quiz, !qs.isEmpty {
                  Text(
                    tr("Questions", "答题进度") + "  \(s.data.answers[m.id]?.count ?? 0) / \(qs.count)"
                  ).font(.caption.bold()).foregroundStyle(Color.sea)
                }
              }.panel()
            }.buttonStyle(.plain).accessibilityIdentifier("entry-" + m.id)
          }
          if count < items.count { Button(tr("Load more", "加载更多")) { count += 60 }.padding() }
        }
      }.padding(.horizontal, 20).padding(.bottom, 30)
    }.scrollDismissesKeyboard(.interactively).canvas().toolbar(.hidden, for: .navigationBar)
      .onChange(of: section) { _, _ in
        query = ""
        count = 60
      }
      .fileImporter(
        isPresented: $file,
        allowedContentTypes: [.json, .plainText, UTType(filenameExtension: "md") ?? .plainText]
      ) { result in
        do {
          let url = try result.get()
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          review = try LessonFile(
            raw: Data(contentsOf: url, options: .mappedIfSafe), filename: url.lastPathComponent,
            revision: s.data.revision, kind: section == 1 ? .listening : .reading)
        } catch { s.error = error.localizedDescription }
      }.sheet(item: $review) { FileLessonView(lesson: $0) }
      .sheet(isPresented: $adding) {
        Editor(kind: section == 0 ? .reading : section == 1 ? .listening : .word)
      }
  }
}
struct MaterialView: View {
  let item: Material
  var body: some View { if item.kind == .word { WordPage(item: item) } else { Reader(item: item) } }
}
struct Editor: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var kind: Kind
  @State var title = ""
  @State var bodyText = ""
  @State var example = ""
  @State var message = ""
  var body: some View {
    NavigationStack {
      Form {
        Picker(tr("Add to", "添加到"), selection: $kind) {
          ForEach(Kind.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        TextField(kind == .word ? tr("Word or phrase", "单词或短语") : tr("Title", "标题"), text: $title)
          .textInputAutocapitalization(.never)
        TextField(
          kind == .word ? tr("Definition", "释义") : tr("English text", "英文原文"), text: $bodyText,
          axis: .vertical
        ).lineLimit(3...15)
        if kind == .word {
          TextField(tr("Example sentence", "例句"), text: $example, axis: .vertical)
        }
        if !message.isEmpty { Text(message).foregroundStyle(.red) }
      }.navigationTitle(tr("Add material", "添加材料")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "取消")) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(tr("Save", "保存")) {
              let item = Material(
                kind: kind, title: title.clean, body: bodyText.clean,
                example: example.clean.isEmpty ? nil : example.clean,
                topic: tr("My collection", "我的材料"))
              if s.apply(Batch(revision: s.data.revision, items: [item]), fromAgent: false) {
                dismiss()
              } else {
                message = s.error ?? ""
                s.error = nil
              }
            }.disabled(title.clean.isEmpty || bodyText.clean.isEmpty)
          }
        }
    }
  }
}
struct Note: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  var item: Material
  @State var text = ""
  var body: some View {
    NavigationStack {
      TextEditor(text: $text).padding().navigationTitle(item.title).navigationBarTitleDisplayMode(
        .inline
      ).onAppear { text = s.data.notes[item.id] ?? "" }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "取消")) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(tr("Save", "保存")) {
              if s.edit({ $0.notes[item.id] = text.clean.isEmpty ? nil : text.clean }) { dismiss() }
            }
          }
        }
    }.modifier(ErrorPresenter())
  }
}
struct ItemTools: View {
  @EnvironmentObject var s: Store
  let item: Material
  @State var note = false
  @State var ask = false
  var body: some View {
    HStack {
      Star(item: item)
      Spacer()
      Button {
        note = true
      } label: {
        Label(tr("Note", "笔记"), systemImage: "square.and.pencil")
      }
      Spacer()
      Button {
        ask = true
      } label: {
        Label(tr("Ask Agent", "问 Agent"), systemImage: "bubble.left")
      }
    }.frame(minHeight: 44).sheet(isPresented: $note) { Note(item: item) }.sheet(isPresented: $ask) {
      Ask(item: item)
    }
  }
}
struct WordPage: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  var item: Material
  var body: some View {
    let m = s.index[item.id] ?? item
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text(m.title).font(.book(.largeTitle)).textSelection(.enabled)
        Button {
          audio.play(m.title)
        } label: {
          Label(tr("Listen", "朗读"), systemImage: "speaker.wave.2.fill").frame(minHeight: 44)
        }
        Definition(m: m)
        if let ex = m.example {
          Button {
            audio.play(ex)
          } label: {
            Label(ex, systemImage: "speaker.wave.2").font(.system(.title3, design: .serif))
              .lineSpacing(7).multilineTextAlignment(.leading).panel()
          }
        }
        if let tip = m.tip { Text(tip) }
        if let note = s.data.notes[m.id] { Text(note).panel(.butter) }
        ItemTools(item: m)
        Button(tr("Practise this word", "练习此词")) {
          s.startRound([TaskCard(item: m, mode: .meaning)])
        }.buttonStyle(Primary())
        NavigationLink {
          DictionaryView(query: m.title)
        } label: {
          Label(tr("Open dictionary", "打开词典"), systemImage: "text.book.closed").frame(minHeight: 44)
        }
        if let credit = m.credit { Text(credit).font(.caption).foregroundStyle(.secondary) }
        References(sources: m.sources ?? [])
      }.padding(20)
    }.canvas().navigationBarTitleDisplayMode(.inline).onDisappear { audio.stop() }
  }
}
struct References: View {
  var sources: [Source]
  var body: some View {
    ForEach(Array(sources.enumerated()), id: \.offset) { _, src in
      if let u = src.link {
        Link(destination: u) {
          Label(src.title, systemImage: "arrow.up.right.square").font(.footnote.weight(.medium))
            .multilineTextAlignment(.leading).frame(minHeight: 40)
        }
      }
    }
  }
}
struct DictionaryEntry {
  var word = "", zh = "", phon = "", forms = [String](), senses = [String](),
    examples = [[String]](), phrases = [[String]](), relatives = [String]()
  static func find(_ q: String) -> Self? {
    let key = q.key.replacingOccurrences(of: "’", with: "'")
    guard !key.isEmpty, key.count <= 120 else { return nil }
    var db: OpaquePointer?
    guard
      sqlite3_open_v2(Store.resource("dictionary.sqlite").path, &db, SQLITE_OPEN_READONLY, nil)
        == SQLITE_OK
    else {
      sqlite3_close(db)
      return nil
    }
    defer { sqlite3_close(db) }
    func get(_ table: String, _ word: String) -> [String] {
      var st: OpaquePointer?
      defer { sqlite3_finalize(st) }
      guard
        sqlite3_prepare_v2(db, "SELECT * FROM " + table + " WHERE word=?", -1, &st, nil)
          == SQLITE_OK
      else { return [] }
      sqlite3_bind_text(st, 1, word, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
      guard sqlite3_step(st) == SQLITE_ROW else { return [] }
      return (0..<sqlite3_column_count(st)).map {
        sqlite3_column_text(st, $0).map { String(cString: $0) } ?? ""
      }
    }
    var term = get("terms", key)
    guard term.count == 5 else { return nil }
    let original = term[3].split(separator: "/").first { $0.hasPrefix("0:") }.map {
      String($0.dropFirst(2))
    }
    if let original {
      let row = get("terms", original)
      if row.count == 5 { term = row }
    }
    let word = term[0]
    func rows(_ table: String) -> [Any] {
      guard let text = get(table, word).last else { return [] }
      return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [Any] ?? []
    }
    let forms = term[3].split(separator: "/").filter { !$0.hasPrefix("1:") }.map {
      String($0.dropFirst(2))
    }
    let senses = rows("senses").compactMap { v -> String? in
      guard let a = v as? [Any], a.count > 2, let line = a[2] as? String else { return nil }
      return (a[0] as? String ?? "") + ". " + line
    }
    return Self(
      word: word, zh: term[1], phon: term[2], forms: Array(Set(forms)).sorted(), senses: senses,
      examples: rows("examples") as? [[String]] ?? [],
      phrases: rows("phrases") as? [[String]] ?? [],
      relatives: rows("morphology") as? [String] ?? [])
  }
}
struct DictionaryView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  @State var query = ""
  @State var entry: DictionaryEntry?
  @State var searched = false
  @State var asking = false
  var sentence: String = ""
  var encounter: String? = nil
  @State var clip = false
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 15) {
        HStack {
          Image(systemName: "magnifyingglass")
          TextField(tr("Word or phrase", "单词或短语"), text: $query).autocorrectionDisabled()
            .textInputAutocapitalization(.never).accessibilityIdentifier("lookup")
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
          }
        }.panel()
        if !sentence.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text(sentence).font(.book(.body)).lineSpacing(4)
            HStack {
              Button(tr("Save phrase", "保存表达")) { clip = true }
              Spacer()
              Button(tr("Ask Agent", "问 Agent")) { asking = true }
            }.frame(minHeight: 44).font(.subheadline.bold())
          }.panel(.mist)
        }
        if let e = entry {
          let existing = s.terms[e.word.key].flatMap { s.index[$0] }
          HStack {
            Text(e.word).font(.book(.largeTitle))
            Spacer()
            Button {
              audio.play(e.word)
            } label: {
              Image(systemName: "speaker.wave.2.fill").iconButton()
            }
          }
          WordProgress(entry: e, sentence: sentence)
          if !e.phon.isEmpty { Text("/" + e.phon + "/").foregroundStyle(.secondary) }

          if let m = existing {
            ItemTools(item: m)
            NavigationLink(tr("Study entry", "查看词条")) { WordPage(item: m) }
          } else {
            Button(tr("Save to notebook", "保存到笔记本")) {
              let m = Material(
                kind: .word, title: e.word, body: e.zh.isEmpty ? e.word : e.zh,
                example: e.examples.first?.first, topic: "Dictionary",
                credit: e.examples.first?.last)
              if s.apply(Batch(revision: s.data.revision, items: [m]), fromAgent: false) {
                s.bookmark(m)
              }
            }.buttonStyle(Primary())
          }
          if !e.forms.isEmpty { Text(e.forms.joined(separator: ", ")).foregroundStyle(Color.sea) }
          if !e.senses.isEmpty && tr("en", "zh") == "en" {
            DisclosureGroup("Chinese meaning") { Text(e.zh).textSelection(.enabled) }
          } else {
            Text(e.zh).textSelection(.enabled)
          }
          if !e.senses.isEmpty {
            SectionTitle(tr("Meanings", "英文释义"))
            ForEach(Array(e.senses.prefix(10).enumerated()), id: \.offset) { i, t in
              Text("\(i+1). " + t)
            }
          }
          ForEach(Array(e.examples.prefix(4).enumerated()), id: \.offset) { _, ex in
            if let line = ex.first {
              VStack(alignment: .leading, spacing: 8) {
                Button {
                  audio.play(line)
                } label: {
                  Label(line, systemImage: "speaker.wave.2").multilineTextAlignment(.leading)
                }
                if ex.count > 1 { DisclosureGroup(tr("Translation", "翻译")) { Text(ex[1]) } }
                if ex.count > 2 { Text(ex[2]).font(.caption2).foregroundStyle(.secondary) }
              }.panel()
            }
          }
          if !e.phrases.isEmpty {
            SectionTitle(tr("Phrases", "短语"))
            ForEach(Array(e.phrases.prefix(8).enumerated()), id: \.offset) { _, p in
              Text(p.joined(separator: "  "))
            }
          }
          if !e.relatives.isEmpty {
            Text(e.relatives.joined(separator: ", ")).foregroundStyle(.secondary)
          }
        } else if searched {
          ContentUnavailableView.search(text: query)
          if sentence.isEmpty {
            Button(tr("Ask about this expression", "问 Agent 这个表达")) { asking = true }.buttonStyle(
              Primary())
          }
        } else {
          ContentUnavailableView(
            tr("Offline dictionary", "离线词典"), systemImage: "text.book.closed",
            description: Text(tr("Definitions, forms and examples", "查询释义、词形和例句")))
        }
      }.padding(20)
    }.canvas().navigationTitle(tr("Dictionary", "词典")).navigationBarTitleDisplayMode(.inline)
      .scrollDismissesKeyboard(.immediately)
      .sheet(isPresented: $asking) {
        Ask(
          item: nil, question: tr("Explain this expression: ", "解释这个表达 ") + query + "\n" + sentence)
      }
      .sheet(isPresented: $clip) {
        Editor(kind: .word, title: query.isEmpty ? sentence : query, example: sentence)
      }
      .task(id: query) {
        let value = query
        entry = nil
        searched = false
        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled, !value.clean.isEmpty else { return }
        entry = DictionaryEntry.find(value)
        if value == encounter, let e = entry {
          s.markWord(e, sentence: sentence, known: false, automatic: true)
        }
        searched = true
      }
      .onDisappear { audio.stop() }
  }
}
