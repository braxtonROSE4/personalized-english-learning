import SQLite3
import SwiftUI
import UniformTypeIdentifiers

struct Shelf: View {
  @EnvironmentObject var s: Store
  @Environment(\.dynamicTypeSize) var type
  @State var section: ShelfFocus = .all
  @State var query = ""
  @State var adding = false
  @State var file = false
  @State var review: LessonFile?
  @State var filter = 0
  @State private var searching = false
  @State private var savedOnly = false
  @State private var selectedTopic = ""
  @State private var race = false
  @FocusState private var searchFocused: Bool

  // Rank only the combined shelf. The other tabs retain the original order,
  // including the order of a learner's own imported lists.
  var matches: [Material] {
    let weak = section == .notebook ? s.weakIDs : []
    let search = query.clean
    let saved = s.data.saved
    let notes = s.data.notes
    let results = s.catalog.filter { [section, savedOnly, selectedTopic, filter] m in
      if savedOnly && !saved.contains(m.id) { return false }
      let ok: Bool
      switch section {
      case .read: ok = m.kind == .reading
      case .listen: ok = m.kind == .listening
      case .words: ok = m.kind == .word
      case .all: ok = m.kind != .word || !search.isEmpty || savedOnly
      case .notebook:
        switch filter {
        case 1: ok = saved.contains(m.id)
        case 2: ok = weak.contains(m.id)
        case 3: ok = notes[m.id] != nil
        default:
          ok = weak.contains(m.id) || saved.contains(m.id) || notes[m.id] != nil
        }
      }
      return ok && (selectedTopic.isEmpty || m.shelfTopic == selectedTopic)
        && (search.isEmpty || m.title.localizedCaseInsensitiveContains(search)
          || m.body.localizedCaseInsensitiveContains(search)
          || (m.topic ?? "").localizedCaseInsensitiveContains(search)
          || (m.topic?.hasPrefix("F1") == true
            && m.shelfTopic.localizedCaseInsensitiveContains(search))
          || (notes[m.id] ?? "").localizedCaseInsensitiveContains(search))
    }
    guard section == .all, search.isEmpty, !savedOnly else { return results }
    let personal = Set(s.data.materials.map(\.id))
    let interests = s.interests
    var buckets = [[Material]](repeating: [], count: 5)
    for m in results {
      let rank: Int
      if personal.contains(m.id) {
        rank = 0
      } else if s.matches(m, interests) {
        rank = 1
      } else if m.id.hasPrefix("field-") {
        rank = 2
      } else {
        rank = 3
      }
      buckets[s.finishedReading(m) ? 4 : rank].append(m)
    }
    // Alternate listening and reading across the small built-in feature set.
    // Never reorder the learner's own work or explicitly filtered collections.
    var pool = buckets[2]
    var arranged: [Material] = []
    var previous = buckets[1].last ?? buckets[0].last
    while !pool.isEmpty {
      let next: Kind = previous?.kind == .reading ? .listening : .reading
      let index =
        pool.firstIndex { $0.kind == next && $0.shelfTopic != previous?.shelfTopic }
        ?? pool.firstIndex { $0.kind == next } ?? 0
      let current = pool.remove(at: index)
      arranged.append(current)
      previous = current
    }
    buckets[2] = arranged
    return buckets.flatMap { $0 }
  }
  @State var count = 60
  private var filters: some View {
    let includeWords = savedOnly || !query.clean.isEmpty
    let labels = Set(
      s.catalog.lazy.filter { [section] m in
        switch section {
        case .listen: return m.kind == .listening
        case .read: return m.kind == .reading
        case .words: return m.kind == .word
        case .all: return m.kind != .word || includeWords
        case .notebook: return true
        }
      }.compactMap(\.topic)
    )
    let topics = Set(labels.map(Material.topicLabel)).filter { !$0.isEmpty }.sorted()
    let options: [ShelfFocus] = [.all, .read, .listen, .words, .notebook]
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(spacing: 22))
    return layout {
      Menu {
        Button {
          race = true
        } label: {
          Label(tr("Race day in English", "用英语聊比赛"), systemImage: "flag.checkered")
        }.accessibilityIdentifier("race-week")
        Divider()
        Picker(tr("Topic", "主题"), selection: $selectedTopic) {
          Text(tr("All topics", "全部主题")).tag("")
          ForEach(topics, id: \.self) { topic in Text(topic).tag(topic) }
        }
      } label: {
        choice(
          selectedTopic.isEmpty ? tr("All topics", "全部主题") : selectedTopic,
          selected: !selectedTopic.isEmpty)
      }.accessibilityIdentifier("shelf-topic")
      Menu {
        ForEach(options, id: \.self) { option in
          Button {
            section = option
          } label: {
            if section == option {
              Label(typeName(option), systemImage: "checkmark")
            } else {
              Text(typeName(option))
            }
          }
        }
      } label: {
        choice(typeName(section), selected: section != .all)
      }.accessibilityIdentifier("shelf-type").accessibilityLabel(typeName(section))
      if !type.isAccessibilitySize { Spacer(minLength: 0) }
      if section != .notebook {
        Button {
          savedOnly.toggle()
        } label: {
          Image(systemName: savedOnly ? "bookmark.fill" : "bookmark")
            .foregroundStyle(savedOnly ? Color.sea : Color.ink.opacity(0.8))
            .font(.body).padding(.trailing, 4)
            .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
        }.accessibilityIdentifier("shelf-notebook")
          .accessibilityLabel(tr("Saved materials", "收藏的材料"))
          .accessibilityAddTraits(savedOnly ? .isSelected : [])
      }
    }.buttonStyle(.plain).frame(minHeight: 49)
  }
  private func choice(_ name: String, selected: Bool) -> some View {
    HStack(spacing: 6) {
      Text(name).font(.subheadline.weight(selected ? .semibold : .regular))
        .lineLimit(type.isAccessibilitySize ? nil : 1)
      Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium))
    }.foregroundStyle(selected ? Color.sea : Color.ink.opacity(0.77))
      .frame(minHeight: 44).contentShape(Rectangle())
  }
  private func typeName(_ value: ShelfFocus) -> String {
    switch value {
    case .read: return tr("Read", "阅读")
    case .listen: return tr("Listen", "听力")
    case .words: return tr("Words", "词汇")
    case .notebook: return tr("Notes", "笔记")
    case .all: return tr("All types", "全部类型")
    }
  }
  private var head: some View {
    PageHeader(tr("Library", "书库"), tr("Your collection", "学习资料"), shelf: section) {
      Button {
        searching.toggle()
        if !searching { query = "" }
        searchFocused = searching
      } label: {
        Image(systemName: searching ? "xmark" : "magnifyingglass")
          .headerIcon()
      }.buttonStyle(.plain).accessibilityIdentifier("shelf-search")
        .accessibilityLabel(searching ? tr("Close search", "关闭搜索") : tr("Search", "搜索"))
      Menu {
        Button(tr("Write a new entry", "手动添加")) { adding = true }
        Button(tr("Import a word list (JSON)", "导入词库（JSON）")) { file = true }
        Button(
          section == .listen
            ? tr("Import listening (MD or JSON)", "导入听力（MD 或 JSON）")
            : tr("Import reading (MD or JSON)", "导入阅读（MD 或 JSON）")
        ) { file = true }
        Button(tr("Ask to create", "请 Ask 创建")) { s.openAgent() }
      } label: {
        Image(systemName: "plus").headerIcon()
      }.buttonStyle(.plain).accessibilityLabel(tr("Add", "添加")).accessibilityIdentifier("add")
    }
  }
  var body: some View {
    let items = matches
    LearningScroll {
      HStack(spacing: 6) { SubpageBack(); head }
    } content: {
      VStack(alignment: .leading, spacing: 0) {
        if searching || section == .notebook {
          HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(
              section == .all
                ? tr("Search words and lessons", "搜索词汇和课程")
                : tr(
                  items.count == 1 ? "Search 1 entry" : "Search \(items.count) entries",
                  "搜索 \(items.count) 条内容"), text: $query
            )
            .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            .focused($searchFocused)
            if !query.isEmpty {
              Button {
                query = ""
              } label: {
                Image(systemName: "xmark.circle.fill").frame(minWidth: 36, minHeight: 44)
              }.accessibilityLabel(tr("Clear search", "清空搜索"))
            }
            NavigationLink {
              DictionaryView()
            } label: {
              Image(systemName: "text.book.closed").frame(width: 44, height: 44)
            }.accessibilityLabel(tr("Dictionary", "词典")).accessibilityIdentifier("dictionary")
          }.padding(.leading, 14).padding(.trailing, 4).frame(minHeight: 46)
            .background(Color.sheet, in: Capsule()).padding(.bottom, 8)
        }
        filters
        Divider()
        if section == .notebook {
          Picker(tr("Filter notebook", "筛选笔记本"), selection: $filter) {
            Text(tr("All entries", "全部内容")).tag(0)
            Text(tr("Bookmarks", "已收藏")).tag(1)
            Text(tr("To revisit", "错题")).tag(2)
            Text(tr("With notes", "有笔记")).tag(3)
          }.pickerStyle(.menu)
          if items.contains(where: { $0.kind == .word }) {
            Button(tr("Practise notebook", "练习笔记本")) { s.startRound(s.notebook(items)) }
              .buttonStyle(Primary())
          }
          Divider().padding(.top, 8)
        }
        if items.isEmpty {
          ContentUnavailableView(
            tr("No matches", "暂无匹配内容"), systemImage: "books.vertical",
            description: Text(tr("Try a different search or add a lesson.", "更换关键词或添加材料。")))
          Button(tr("Show everything", "显示全部")) {
            section = .all
            query = ""
            savedOnly = false
            selectedTopic = ""
            filter = 0
          }.frame(maxWidth: .infinity, minHeight: 44)
        }
        LazyVStack(spacing: 0) {
          ForEach(items.prefix(count)) { m in
            NavigationLink {
              MaterialView(item: m)
            } label: {
              ShelfEntry(item: m)
            }.buttonStyle(.plain).accessibilityIdentifier("entry-" + m.id)
            Divider().opacity(0.65)
          }
          if count < items.count { Button(tr("Load more", "加载更多")) { count += 60 }.padding() }
        }
        TutorBar(
          request: tr("Create a lesson about ", "请帮我生成一份练习，话题是"),
          label: tr("Create a lesson", "制作学习材料")
        ).padding(.top, 16)
      }.padding(.horizontal, 20).padding(.bottom, 30)
    }.scrollDismissesKeyboard(.interactively).canvas().toolbar(.hidden, for: .navigationBar)
      .onDisappear { searchFocused = false }
      .navigationDestination(isPresented: $race) { GrandPrixStories() }
      .onChange(of: selectedTopic) { _, _ in count = 60 }
      .onChange(of: query) { _, _ in count = 60 }
      .onChange(of: section) { _, value in
        searchFocused = false
        if value == .notebook {
          savedOnly = false
          selectedTopic = ""
        }
        if !searching { query = "" }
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
            revision: s.data.revision, kind: section == .listen ? .listening : .reading)
        } catch { s.error = error.localizedDescription }
      }.sheet(item: $review) { FileLessonView(lesson: $0) }
      .sheet(isPresented: $adding) {
        Editor(
          kind: section == .read || section == .all
            ? .reading : section == .listen ? .listening : .word)
      }
  }
}

extension Material {
  fileprivate var shelfTopic: String { Self.topicLabel(topic ?? "") }
  fileprivate static func topicLabel(_ raw: String) -> String {
    let t = raw.clean
    return t == "F1" || t.hasPrefix("F1 20") ? "Formula 1" : t
  }
}
struct ShelfEntry: View {
  @EnvironmentObject var s: Store
  @Environment(\.dynamicTypeSize) private var type
  let item: Material
  @State private var photo: PhotoCredit?
  private var subtitle: String {
    return [
      item.shelfTopic, item.kind == .reading ? tr("Read", "阅读") : tr("Listen", "听力"), item.readingDuration,
    ]
    .filter { !$0.isEmpty }.joined(separator: "  ·  ")
  }
  var body: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 7) {
        Text(item.title).font(InkUI.read(23)).tracking(-0.5)
          .lineLimit(type.isAccessibilitySize ? nil : 3)
          .foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 6) {
          if item.kind == .word {
            Text(item.body).lineLimit(2).font(.subheadline)
          } else {
            Text(subtitle).lineLimit(type.isAccessibilitySize ? nil : 2)
          }
          if item.kind == .word && s.data.completed.contains(item.id) {
            Image(systemName: "checkmark.circle.fill").accessibilityLabel(tr("Completed", "已完成"))
          }
          if s.data.saved.contains(item.id) {
            Image(systemName: "bookmark.fill").accessibilityLabel(tr("Saved", "已收藏"))
          }
        }.font(.footnote).foregroundStyle(Color.ink.opacity(0.65))
        if item.kind != .word {
          HStack(spacing: 6) {
            if s.finishedReading(item) {
              Image(systemName: "checkmark.circle.fill").accessibilityLabel(tr("Completed", "已完成"))
            }
            Text(s.readingStatus(item)).accessibilityIdentifier("shelf-reading-status")
          }.font(.footnote.weight(.medium)).foregroundStyle(Color.sea)
        }
        if let note = s.data.notes[item.id] {
          Text(note).font(.subheadline).foregroundStyle(Color.sea)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      if item.kind != .word && !type.isAccessibilitySize {
        ZStack {
          InkPaper(color: item.kind == .reading ? InkUI.yellow : InkUI.purple, radius: 14)
          Image(systemName: item.kind.icon).font(.title2).foregroundStyle(Color.ink.opacity(0.6))
            .accessibilityHidden(true)
          PhotoPlate(item: item, caption: $photo).opacity(photo == nil ? 0 : 1)
        }.frame(width: 84, height: 68).clipShape(RoundedRectangle(cornerRadius: 14))
      }
    }.padding(.vertical, 16).contentShape(Rectangle()).multilineTextAlignment(.leading)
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
        Label("Ask", systemImage: "bubble.left")
      }
    }.frame(minHeight: 44).sheet(isPresented: $note) { Note(item: item) }.fullScreenCover(
      isPresented: $ask
    ) {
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
        InkWordCard(item: m) { audio.play(m.title) }.frame(maxWidth: .infinity)
        Definition(m: m)
        if let ex = m.example {
          Button {
            audio.play(ex)
          } label: {
            Label(ex, systemImage: "speaker.wave.2").font(.editorial(21, relativeTo: .title3))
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
    }.canvas().navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar).onDisappear {
      audio.stop()
    }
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
  var definitions: [WordSense] = []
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
    let raw = rows("senses")
    let senses = raw.compactMap { v -> String? in
      guard let a = v as? [Any], a.count > 2, let line = a[2] as? String else { return nil }
      return (a[0] as? String ?? "") + ". " + line
    }
    return Self(
      word: word, zh: term[1], phon: term[2], forms: Array(Set(forms)).sorted(), senses: senses,
      examples: rows("examples") as? [[String]] ?? [],
      phrases: rows("phrases") as? [[String]] ?? [],
      relatives: Array(Set((rows("morphology") as? [String] ?? []) + (rows("links") as? [String] ?? []))).sorted(), definitions: raw.compactMap(WordSense.init))
  }
}
extension Store {
  // The dictionary shows attempts, independently of the remaining quota and new-word credit.
  var dictionaryWordsToday: [Material] {
    var seen = Set<String>()
    return data.attempts.reversed().compactMap { attempt in
      guard attempt.day == today, let item = index[attempt.item], item.isTerm,
        !item.title.clean.isEmpty, seen.insert(item.title.key).inserted else { return nil }
      return item
    }
  }
}

private struct DictionaryToday: View {
  @EnvironmentObject private var s: Store
  @Environment(\.scenePhase) private var phase
  @State private var showAll = false
  @State private var filter = ""
  let choose: (Material) -> Void

  var body: some View {
    let studied = s.dictionaryWordsToday
    let preview = studied.isEmpty ? s.todayCards.map(\.item).filter(\.isTerm).prefix(5) : studied.prefix(5)
    VStack(spacing: 0) {
      if !preview.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text(studied.isEmpty ? tr("Up next", "待练词汇") : tr("Today’s words", "今日词汇"))
              .font(.subheadline.weight(.medium)).foregroundStyle(WordField.muted)
              .accessibilityIdentifier("dictionary-words-heading")
            Spacer()
            if studied.count > 5 {
              Button(tr("See all (\(studied.count))", "查看全部（\(studied.count)）")) {
                filter = ""
                showAll = true
              }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                .accessibilityIdentifier("dictionary-today-all")
            }
          }
          ForEach(preview) { item in row(item) }
        }.studyPaper()
      }
    }
    .sheet(isPresented: $showAll) {
      NavigationStack {
        List(studied.filter { filter.clean.isEmpty || $0.title.localizedCaseInsensitiveContains(filter.clean) }) {
          item in row(item)
        }.searchable(text: $filter, prompt: tr("Word or phrase", "单词或短语"))
          .navigationTitle(tr("Today’s words", "今日词汇")).navigationBarTitleDisplayMode(.inline)
          .toolbar { Close() }
      }
    }
    .task(id: phase) {
      guard phase == .active else { return }
      while !Task.isCancelled {
        s.receiveMacStudy()
        do { try await Task.sleep(for: .seconds(10)) } catch { return }
      }
    }
  }

  private func row(_ item: Material) -> some View {
    Button {
      showAll = false
      choose(item)
    } label: {
      HStack {
        Text(item.title).font(.system(.title3, design: .rounded, weight: .medium))
          .multilineTextAlignment(.leading)
        Spacer()
        Image(systemName: "arrow.up.left").font(.footnote).foregroundStyle(WordField.blue)
      }.frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

struct DictionaryView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  @State var query = ""
  var sentence: String = ""
  var encounter: String? = nil
  var origin: String = ""
  @FocusState private var typing: Bool
  @State private var notes: WordNotes?
  @State private var searched = false
  @State private var asking = false
  @State private var questionItem: Material?
  @State private var note: Material?
  @State private var saving: StudyClip?
  @State private var clip = false
  @State private var expanded = false
  @State private var translated = true
  @State private var contextTranslation = ""
  @State private var studyItem: Material?
  @State private var requested: String?
  @State private var retry = false
  @State private var settings = false
  @State private var loadedQuery: String?

  private func material(_ word: String) -> Material? {
    s.terms[word.key].flatMap { s.index[$0] }
  }
  private func keep(_ whole: Bool) {
    saving = StudyClip(term: query.clean, sentence: sentence,
      source: origin.isEmpty ? tr("Dictionary", "词典") : origin,
      meaning: notes?.entry?.zh ?? "", note: "", whole: whole)
  }

  private var search: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").foregroundStyle(WordField.muted)
      TextField(tr("Word or phrase", "单词或短语"), text: $query)
        .autocorrectionDisabled().textInputAutocapitalization(.never)
        .focused($typing).submitLabel(.search).onSubmit { typing = false }
        .accessibilityIdentifier("lookup")
      if !query.isEmpty {
        Button { query = ""; typing = true } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(WordField.muted)
            .frame(width: 44, height: 44)
        }.accessibilityLabel(tr("Clear", "清除")).accessibilityIdentifier("lookup-clear")
      }
    }.padding(.leading, 17).padding(.trailing, 3).frame(minHeight: 48)
      .background(Color.sheet, in: Capsule())
  }

  private func bookmark(_ e: DictionaryEntry) {
    let m = Material(kind: .word, title: e.word, body: e.zh.isEmpty ? e.word : e.zh,
      example: e.examples.first?.first, topic: "Dictionary", credit: e.examples.first?.last)
    if s.apply(Batch(revision: s.data.revision, items: [m]), fromAgent: false) {
      s.bookmark(m)
    }
  }

  private func heading(_ e: DictionaryEntry) -> some View {
    let existing = material(e.word)
    let lines = e.zh.components(separatedBy: .newlines).map {
      WordNotes.phraseGloss($0).replacingOccurrences(of: ", ", with: "、")
    }.filter { !$0.isEmpty }
    let firstSense = e.definitions.first?.translations.filter(EntryBatch.valid).joined(separator: "、") ?? ""
    let summary = lines.first.map { line in
      line.contains(" · ") || firstSense.isEmpty ? line : firstSense
    } ?? firstSense
    return VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 0) {
        Text(e.word).foregroundStyle(Color.ink).font(.system(size: 34, weight: .medium, design: .rounded))
          .tracking(-0.55).fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader).frame(maxWidth: .infinity, alignment: .leading)
        if let existing {
          Star(item: existing)
        } else {
          Button { bookmark(e) } label: {
            Image(systemName: "bookmark").frame(width: 44, height: 44)
          }.accessibilityLabel(tr("Save to notebook", "保存到笔记本"))
        }
        Menu {
          if let existing {
            Button { studyItem = existing } label: {
              Label(tr("Study entry", "查看词条"), systemImage: "book")
            }
            Button { note = existing } label: {
              Label(tr("Note", "笔记"), systemImage: "square.and.pencil")
            }
          }
          Button { questionItem = existing; asking = true } label: {
            Label("Ask", systemImage: "bubble.left")
          }
        } label: {
          Image(systemName: "ellipsis").frame(width: 44, height: 44)
        }.accessibilityLabel(tr("More", "更多")).accessibilityIdentifier("dictionary-menu")
      }.foregroundStyle(WordField.blue).padding(.trailing, -9)
      HStack(spacing: 0) {
        if !e.phon.isEmpty { Text("/" + e.phon + "/").font(.subheadline).foregroundStyle(WordField.blue) }
        EntrySound(line: e.word, head: true).padding(.leading, e.phon.isEmpty ? -10 : 0)
      }.padding(.top, -5)
      if !summary.isEmpty {
        let collapse = lines.count > 1 || e.zh.count > 38 || (!lines.isEmpty && lines.first != summary)
        if collapse {
          Button {
            withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
          } label: {
            HStack(alignment: .firstTextBaseline) {
              Text(expanded ? tr("Chinese meanings", "中文释义") : summary)
                .accessibilityIdentifier("lookup-gloss")
                .font(.body.weight(.medium)).multilineTextAlignment(.leading).lineLimit(2)
              Spacer()
              Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.bold())
                .foregroundStyle(WordField.blue)
            }.frame(minHeight: 44).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityIdentifier("dictionary-summary")
        }
        if expanded || !collapse {
          Text(expanded ? lines.joined(separator: "\n") : summary).lineSpacing(6).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 5)
        }
      }
    }.padding(.horizontal, 18).padding(.top, 15).padding(.bottom, 11)
      .background(InkPaper(color: WordField.wash, radius: WordField.radius))
  }

  private var context: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text([tr("In context", "原句"), origin].filter { !$0.isEmpty }.joined(separator: " · "))
        .font(.subheadline.weight(.medium)).foregroundStyle(WordField.muted)
      EntryLine(sentence: sentence, word: encounter ?? query.clean, translation: contextTranslation)
      HStack {
        Button(tr("Save phrase", "保存表达")) { keep(false) }.disabled(query.clean.isEmpty)
          .accessibilityIdentifier("lookup-phrase")
        Spacer()
        Button(tr("Save sentence", "存原句")) { keep(true) }.accessibilityIdentifier("lookup-sentence")
        Spacer()
        Button("Ask") { questionItem = nil; asking = true }
      }.frame(minHeight: 44).font(.subheadline.weight(.semibold)).padding(.bottom, -9)
    }.studyPaper()
  }

  private func completeExamples(_ word: String) async {
    guard let notes, requested == query else { return }
    let missing = notes.missingTranslations(word).filter { $0.kind == "sentence" }
    do {
      for start in stride(from: 0, to: missing.count, by: 8) {
        try Task.checkCancellation()
        let batch = Array(missing.dropFirst(start).prefix(8))
        let values = try await EntryTranslator.shared.fill(batch, tutor: s.tutor, shareable: notes.shareable(word))
        guard !Task.isCancelled, requested == query else { return }
        self.notes?.applyTranslations(values, word: word)
      }
    } catch {
      guard !Task.isCancelled else { return }
      retry = true
    }
    requested = nil
  }

  private func examples(_ rows: [[String]], word: String) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(tr("Examples", "例句")).font(.subheadline.weight(.semibold))
        Spacer()
        if rows.contains(where: { $0.count > 1 && !$0[1].clean.isEmpty }) {
          Button { translated.toggle() } label: {
            Label(tr("Translation", "译文"), systemImage: translated ? "eye" : "eye.slash")
              .font(.subheadline.weight(.medium)).frame(minHeight: 44)
          }.padding(.vertical, -9).accessibilityIdentifier("dictionary-translation")
        }
      }
      ForEach(rows.indices, id: \.self) { i in
        let row = rows[i]
        if let line = row.first {
          EntryLine(sentence: line, word: word, translation: translated && row.count > 1 ? row[1] : "")
        }
      }
      if translated && rows.contains(where: { $0.count > 1 && !EntryBatch.valid($0[1]) }) {
        if requested != nil {
          ProgressView(tr("Translating…", "正在补充例句翻译…")).font(.footnote)
        } else {
          Button {
            if Vault.get("DeepSeek").isEmpty && !ExampleLibrary.configured { settings = true }
            else { requested = query }
          } label: {
            Label(retry ? tr("Retry translation", "重新翻译") : tr("Ask to translate the rest", "让 Ask 补齐例句翻译"),
                  systemImage: retry ? "arrow.clockwise" : "character.bubble")
              .font(.subheadline.weight(.medium)).frame(minHeight: 44)
          }.accessibilityIdentifier("lookup-translate")
        }
      }
      if rows.contains(where: { $0.count > 2 && !$0[2].isEmpty }) {
        DisclosureGroup(tr("Sources", "例句来源")) {
          ForEach(rows.indices, id: \.self) { i in
            if rows[i].count > 2 {
              Text("\(i + 1) · " + rows[i][2]).frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }.font(.footnote).foregroundStyle(WordField.muted)
      }
    }.studyPaper()
  }

  @ViewBuilder private var empty: some View {
    if searched {
      ContentUnavailableView.search(text: query)
      Button(tr("Add your own entry", "手动添加词条")) { clip = true }.buttonStyle(Primary(light: true))
      if sentence.isEmpty {
        Button(tr("Ask about this expression", "让 Ask 解释这个表达")) {
          questionItem = nil; asking = true
        }.buttonStyle(Primary())
      }
    } else if query.clean.isEmpty {
      DictionaryToday { item in
        typing = false
        if DictionaryEntry.find(item.title) != nil { query = item.title }
        else { studyItem = item }
      }
      Text(tr("Offline dictionary", "离线词典")).font(.footnote).foregroundStyle(WordField.muted)
        .frame(maxWidth: .infinity)
    }
  }

  private func lookup() async {
    let value = query
    guard loadedQuery != value || notes == nil else { return }
    requested = nil
    retry = false
    notes = nil
    searched = false
    expanded = false
    try? await Task.sleep(for: .milliseconds(220))
    guard !Task.isCancelled, !value.clean.isEmpty else { return }
    guard let e = DictionaryEntry.find(value) else { searched = true; return }
    // Lookups can change with every keystroke. Read saved translations without starting a model request.
    let item = material(e.word) ?? Material(kind: .word, title: e.word, body: e.zh)
    var loaded = WordNotes(item, sentence: "")
    var rows = e.examples
    for row in loaded.examples.dropFirst(loaded.contextual)
    where !rows.contains(where: { $0.first == row.first }) && rows.count < 5 {
      rows.append(row)
    }
    loaded.examples = rows.map { $0.count == 1 ? $0 + [""] : $0 }
    loaded.contextual = 0
    let cached = await EntryTranslator.shared.cached(loaded.missingTranslations(e.word))
    guard !Task.isCancelled, query == value else { return }
    loaded.applyTranslations(cached, word: e.word)
    // Keep the original source paired with each sentence, including when showing bilingual rows first.
    loaded.examples.sort { lhs, rhs in
      lhs.count > 1 && EntryBatch.valid(lhs[1]) && !(rhs.count > 1 && EntryBatch.valid(rhs[1]))
    }
    loadedQuery = value
    notes = loaded
    if value == encounter, Preferences.current.bool(forKey: "autoQueueLookups") {
      s.markWord(e, sentence: sentence, known: false, automatic: true)
    }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        search
        if let notes, let e = notes.entry {
          heading(e)
          if !sentence.isEmpty { context }
          DictionaryMeanings(entry: e, near: notes.near).id(e.word)
          if !notes.examples.isEmpty { examples(notes.examples, word: e.word) }
          if !e.phrases.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
              Text(tr("Common phrases", "常用搭配")).font(.subheadline.weight(.semibold))
              ForEach(e.phrases.indices, id: \.self) { i in
                let row = e.phrases[i]
                if let phrase = row.first {
                  EntryLine(sentence: phrase, word: e.word,
                    translation: row.count > 1 ? WordNotes.phraseGloss(row[1]) : "")
                }
              }
            }.studyPaper()
          }
        } else {
          if !sentence.isEmpty { context }
          empty
        }
      }.padding(.horizontal, 20).padding(.vertical, 12).environment(\.studyAccent, WordAnswer.target)
    }.canvas().navigationTitle(tr("Dictionary", "词典")).navigationBarTitleDisplayMode(.inline)
      .tint(Color.sea).toolbar(.hidden, for: .tabBar).scrollDismissesKeyboard(.immediately)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if let e = notes?.entry, !typing { WordProgress(entry: e, sentence: sentence).id(e.word) }
      }
      .fullScreenCover(isPresented: $asking) {
        Ask(item: questionItem, question: questionItem == nil
          ? tr("Explain this expression: ", "解释这个表达 ") + query + "\n" + sentence : "")
      }
      .navigationDestination(item: $studyItem) { WordPage(item: $0) }
      .sheet(isPresented: $settings) { Settings() }
      .sheet(item: $note) { Note(item: $0) }
      .sheet(item: $saving) { ClipEditor(clip: $0) }
      .sheet(isPresented: $clip) {
        Editor(kind: .word, title: query.isEmpty ? sentence : query, example: sentence)
      }
      .task(id: query) { await lookup() }
      .task(id: requested) {
        if let word = notes?.entry?.word, requested != nil { await completeExamples(word) }
      }
      .onAppear {
        if let source = material(origin), !sentence.isEmpty {
          contextTranslation = WordNotes.translation(for: sentence, item: source)
        }
      }
      .onDisappear { audio.stop() }
  }
}
