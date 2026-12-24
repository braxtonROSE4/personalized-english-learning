import SwiftUI

struct StudyClip: Codable, Identifiable, Equatable {
  var id = "usage/clip/" + UUID().uuidString
  var term: String
  var sentence: String
  var source: String
  var meaning: String
  var note: String
  var whole: Bool
  var material: Material {
    let title = term.isEmpty ? sentence : term
    return Material(
      id: id, kind: .word, title: title,
      body: !meaning.isEmpty
        ? meaning : (!note.isEmpty ? note : tr("Recall the original sentence.", "回忆原句。")),
      example: sentence.isEmpty ? nil : sentence, topic: source)
  }
}

extension Store {
  @discardableResult func keepClip(_ clip: StudyClip) -> Bool {
    guard !clip.term.clean.isEmpty || !clip.sentence.clean.isEmpty else { return false }
    var copy = data
    var old = copy.clips ?? []
    if let i = old.firstIndex(where: {
      $0.id == clip.id
        || ($0.term.key == clip.term.key && $0.sentence.key == clip.sentence.key
          && $0.whole == clip.whole && $0.source == clip.source)
    }) {
      var updated = clip
      if old[i].id != clip.id && updated.note.isEmpty { updated.note = old[i].note }
      updated.id = old[i].id
      old[i] = updated
    } else {
      old.insert(clip, at: 0)
    }
    copy.clips = old
    copy.revision += 1
    return save(copy, library: true)
  }
}

struct ClipEditor: View {
  @EnvironmentObject private var s: Store
  @Environment(\.dismiss) private var dismiss
  @State var clip: StudyClip
  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker(tr("Keep", "收录"), selection: $clip.whole) {
            Text(tr("Expression", "词语")).tag(false)
            Text(tr("Sentence", "句子")).tag(true)
          }.pickerStyle(.segmented)
          TextField(tr("Word or phrase", "单词或短语"), text: $clip.term)
            .textInputAutocapitalization(.never).accessibilityIdentifier("clip-term")
          TextField(tr("Original sentence", "原句"), text: $clip.sentence, axis: .vertical)
            .lineLimit(2...6).accessibilityIdentifier("clip-sentence")
          TextField(tr("Meaning", "释义"), text: $clip.meaning, axis: .vertical).lineLimit(1...4)
        }
        Section(tr("My note", "我的笔记")) {
          TextField(tr("What helped you remember?", "写下你的理解"), text: $clip.note, axis: .vertical)
            .lineLimit(3...8).accessibilityIdentifier("clip-note")
          if !clip.source.isEmpty {
            Label(clip.source, systemImage: "bookmark").font(.footnote).foregroundStyle(.secondary)
          }
        }
      }.scrollContentBackground(.hidden).canvas()
        .navigationTitle(tr("Notebook", "笔记本")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "取消")) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(tr("Save", "保存")) {
              clip.term = clip.term.clean
              clip.sentence = clip.sentence.clean
              clip.note = clip.note.clean
              if s.keepClip(clip) { dismiss() }
            }.disabled(clip.whole ? clip.sentence.clean.isEmpty : clip.term.clean.isEmpty)
              .accessibilityIdentifier("clip-save")
          }
        }
    }.modifier(ErrorPresenter())
  }
}

struct Notebook: View {
  @EnvironmentObject private var s: Store
  @State private var query = ""
  @State private var group = 0
  @State private var filter = 0
  @State private var editing: StudyClip?
  @State private var dictionary = false
  @State private var limit = 50
  private var categories: [String] {
    [tr("All", "全部"), tr("Words", "词语"), tr("Sentences", "句子"), tr("Materials", "材料")]
  }
  private var choices: [String] {
    [
      tr("All entries", "全部内容"), tr("Bookmarks", "已收藏"), tr("To revisit", "错题"),
      tr("With notes", "有笔记"),
    ]
  }
  private func keep(_ m: Material, _ clip: StudyClip?, _ weak: Set<String>) -> Bool {
    let kind = m.kind != .word ? 3 : (clip?.whole == true || (clip == nil && !m.isTerm) ? 2 : 1)
    guard group == 0 || group == kind else { return false }
    let note = clip?.note ?? s.data.notes[m.id] ?? ""
    let saved = clip != nil || s.data.saved.contains(m.id)
    guard saved || weak.contains(m.id) || !note.isEmpty else { return false }
    if filter == 1 && !saved || filter == 2 && !weak.contains(m.id) || filter == 3 && note.isEmpty {
      return false
    }
    return query.clean.isEmpty
      || [m.title, m.firstExample, m.body, m.topic ?? "", note].contains {
        $0.localizedCaseInsensitiveContains(query.clean)
      }
  }
  var body: some View {
    let weak = s.weakIDs
    let clips = (s.data.clips ?? []).filter { keep($0.material, $0, weak) }
    let byID = Dictionary(uniqueKeysWithValues: clips.map { ($0.id, $0) })
    let ids = s.data.saved.union(weak).union(s.data.notes.keys)
    let legacy = ids.compactMap { $0.hasPrefix("usage/clip/") ? nil : s.index[$0] }
      .filter { keep($0, nil, weak) }.sorted { $0.title.key < $1.title.key }
    let entries = clips.map(\.material) + legacy
    let terms = entries.filter { $0.kind == .word }
    let grouped = Dictionary(grouping: entries, by: { $0.title.key })
    let keys = entries.reduce(into: [String]()) {
      if grouped[$1.title.key]?.first?.id == $1.id { $0.append($1.title.key) }
    }
    LearningScroll {
      PageHeader(tr("Notebook", "笔记本"), "", shelf: .notebook) {
        Button {
          s.openShelf()
        } label: {
          Image(systemName: "books.vertical").headerIcon()
        }
        .accessibilityIdentifier("open-library").accessibilityLabel(tr("Library", "书库"))
        Button {
          editing = StudyClip(
            term: "", sentence: "", source: "Notebook", meaning: "", note: "", whole: false)
        } label: {
          Image(systemName: "plus").headerIcon()
        }.accessibilityIdentifier("notebook-add").accessibilityLabel(tr("Add note", "添加笔记"))
      }.buttonStyle(.plain)
    } content: {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField(tr("Search words and sentences", "搜索单词和句子"), text: $query)
            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier(
              "notebook-search")
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
          }
          Button {
            dictionary = true
          } label: {
            Image(systemName: "text.book.closed").frame(width: 42, height: 44)
          }
          .accessibilityIdentifier("notebook-dictionary").accessibilityLabel(tr("Look up", "查词"))
        }.padding(.leading, 15).padding(.trailing, 6).background(Color.sheet, in: Capsule())
        Picker(tr("Type", "类型"), selection: $group) {
          ForEach(categories.indices, id: \.self) { n in Text(categories[n]).tag(n) }
        }.pickerStyle(.segmented)
        HStack {
          Menu {
            Picker(tr("Filter notebook", "筛选笔记本"), selection: $filter) {
              ForEach(choices.indices, id: \.self) { n in Text(choices[n]).tag(n) }
            }
          } label: {
            Label(choices[filter], systemImage: "line.3.horizontal.decrease")
          }
          .accessibilityIdentifier("notebook-filter")
          Spacer()
          if !terms.isEmpty {
            Button(tr("Practise notebook", "练习笔记本")) { s.startRound(s.notebook(terms)) }
              .accessibilityIdentifier("notebook-practice")
          }
        }.font(.subheadline.weight(.medium)).frame(minHeight: 38).foregroundStyle(Color.sea)
        if entries.isEmpty {
          VStack(spacing: 14) {
            InkMark(size: 64, mood: "look")
            Text(
              query.isEmpty ? tr("Keep a line you like.", "记下一句喜欢的话。") : tr("No matches", "没有匹配内容")
            )
            .font(InkUI.read(28))
            Text(
              tr(
                "Select a word or a sentence while you study, then save it here.",
                "学习时点单词或选中整句话，就能把原句留在这里。")
            )
            .font(.callout).foregroundStyle(.secondary)
            Button {
              s.openShelf()
            } label: {
              Label(tr("Browse library", "浏览书库"), systemImage: "books.vertical")
            }
            .font(.callout.weight(.medium)).foregroundStyle(Color.sea).frame(minHeight: 44)
          }.multilineTextAlignment(.center).padding(30).frame(maxWidth: .infinity)
            .background(InkPaper(color: InkUI.blue, radius: 38))
        } else {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(keys.prefix(limit), id: \.self) { (key: String) in
              if let items = grouped[key], let m = items.first {
                if m.kind == .word {
                  VStack(alignment: .leading, spacing: 12) {
                    HStack {
                      if let clip = byID[m.id], clip.term.isEmpty {
                        StudyText(m.title, source: clip.source, size: 23)
                      } else {
                        Text(m.title).font(InkUI.read(m.title.count > 28 ? 23 : 32))
                      }
                      Spacer()
                      if weak.contains(m.id) {
                        Image(systemName: "arrow.clockwise").foregroundStyle(Color.sea)
                      }
                    }
                    ForEach(items) { item in
                      if let clip = byID[item.id] {
                        if !clip.sentence.isEmpty && clip.sentence != m.title {
                          StudyText(
                            clip.sentence, source: clip.source, size: 21, highlight: clip.term)
                        }
                        if !clip.meaning.isEmpty {
                          Text(clip.meaning).foregroundStyle(.secondary).lineLimit(3)
                        }
                        if !clip.note.isEmpty {
                          Text(clip.note).font(.callout).padding(10).background(
                            InkUI.yellow, in: RoundedRectangle(cornerRadius: 12))
                        }
                        HStack {
                          Text(clip.source).lineLimit(1).foregroundStyle(.secondary)
                          Spacer()
                          Button {
                            editing = clip
                          } label: {
                            Image(systemName: "pencil").frame(width: 38, height: 44)
                          }
                          .accessibilityLabel(tr("Edit", "编辑"))
                          Button {
                            s.startRound([
                              TaskCard(item: item, mode: item.gap == nil ? .meaning : .gap)
                            ])
                          } label: {
                            Image(systemName: "play.circle").frame(width: 38, height: 44)
                          }.accessibilityIdentifier("clip-practice").accessibilityLabel(
                            tr("Practise this", "练这句"))
                          Button {
                            s.openLive(item)
                          } label: {
                            Image(systemName: "bubble.left.and.bubble.right").frame(
                              width: 40, height: 44)
                          }
                          .accessibilityIdentifier("clip-live").accessibilityLabel(
                            tr("Use in conversation", "用它对话"))
                        }.font(.subheadline).foregroundStyle(Color.sea)
                      } else {
                        if !item.firstExample.isEmpty {
                          StudyText(item.firstExample, source: "Notebook", highlight: item.title)
                        }
                        if let note = s.data.notes[item.id] { Text(note).font(.callout) }
                        HStack {
                          NavigationLink(tr("View word", "查看词条")) { WordPage(item: item) }
                          Spacer()
                          Button(tr("Live Chat", "用它对话")) { s.openLive(item) }
                            .accessibilityIdentifier("saved-live")
                        }.font(.subheadline.weight(.medium)).foregroundStyle(Color.sea).frame(
                          minHeight: 44)
                      }
                    }
                  }.padding(.vertical, 16)
                } else {
                  NavigationLink {
                    MaterialView(item: m)
                  } label: {
                    ShelfEntry(item: m)
                  }
                }
                Divider()
              }
            }
            if keys.count > limit { Button(tr("Load more", "加载更多")) { limit += 50 }.padding() }
          }
        }
      }.padding(.horizontal, 20).padding(.bottom, 36).buttonStyle(.plain)
    }.canvas().toolbar(.hidden, for: .navigationBar).scrollDismissesKeyboard(.immediately)
      .sheet(item: $editing) { ClipEditor(clip: $0) }
      .sheet(isPresented: $dictionary) {
        NavigationStack { DictionaryView(query: query).toolbar { Close() } }
      }
  }
}
