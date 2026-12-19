import AVFoundation
import SwiftUI

@MainActor final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
  let synth = AVSpeechSynthesizer()
  @Published var playing = false
  @Published var paused = false
  @Published var position = 0
  var current: AVSpeechUtterance?
  var sample: AVSpeechSynthesisVoice?
  func preview(_ id: String, _ accent: String) {
    sample = AVSpeechSynthesisVoice(identifier: id) ?? AVSpeechSynthesisVoice(language: accent)
    play("I’ll meet you at the station in ten minutes.")
    sample = nil
  }
  var lines = [String]()
  var rate: Float = 1, single = false
  override init() {
    super.init()
    synth.delegate = self
    synth.usesApplicationAudioSession = false
  }
  func play(_ text: String) {
    play(
      [text], from: 0,
      speed: Float(
        Preferences.current.double(forKey: "rate") == 0
          ? 1 : Preferences.current.double(forKey: "rate")))
  }
  func play(_ words: [String], from index: Int, speed: Float, once: Bool = false) {
    stop()
    single = once
    lines = words
    rate = speed
    position = index
    speak()
  }
  func speak() {
    guard lines.indices.contains(position) else {
      stop()
      return
    }
    let v = AVSpeechUtterance(string: lines[position])
    v.voice =
      sample ?? AVSpeechSynthesisVoice(
        identifier: Preferences.current.string(forKey: "voiceID") ?? "")
      ?? AVSpeechSynthesisVoice(
        language: Preferences.current.string(forKey: "accent") ?? "en-US")
    v.rate = 0.48 * rate
    current = v
    playing = true
    paused = false
    synth.speak(v)
  }
  func toggle() {
    if paused {
      if synth.continueSpeaking() { paused = false }
    } else if synth.pauseSpeaking(at: .immediate) {
      paused = true
    }
  }
  func stop() {
    current = nil
    playing = false
    paused = false
    synth.stopSpeaking(at: .immediate)
  }
  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    Task { @MainActor in
      guard self.current === utterance else { return }
      if !self.single && self.position + 1 < self.lines.count {
        self.position += 1
        self.speak()
      } else {
        self.stop()
      }
    }
  }
}
func ratingName(_ rating: Int) -> String {
  switch rating {
  case 1: return tr("Unknown", "不认识")
  case 2: return tr("Unsure", "模糊")
  default: return tr("Familiar", "熟悉")
  }
}
struct Practice: View {
  @EnvironmentObject var s: Store
  @State var group = "focus"
  var daily: String { s.dailySource }
  @State var topic = ""
  @State var shuffle = true
  var words: [Material] {
    if let words = s.groups[group] {
      return words.compactMap { s.terms[$0.key].flatMap { s.index[$0] } }
    }
    if group.hasPrefix("list/") { return s.listMembers(group) }
    switch group {
    case "today": return s.todayWords
    case "saved": return s.catalog.filter { $0.kind == .word && s.data.saved.contains($0.id) }
    case "missed":
      let ids = s.weakIDs
      return s.catalog.filter { ids.contains($0.id) }
    case "personal": return s.data.materials.filter { $0.kind == .word }
    case "slang": return s.catalog.filter { $0.id.hasPrefix("spoken/") }
    case "topic": return s.catalog.filter { $0.kind == .word && $0.topic == topic }
    case "all": return s.catalog.filter { $0.kind == .word }
    default:
      return s.catalog.filter {
        $0.kind == .word && ($0.opener != nil || $0.id.hasPrefix("usage/"))
      }
    }
  }
  var body: some View {
    let list = words
    let due = s.due
    let new = s.schedule.cards
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        PageHeader(tr("Practice", "练习"), tr("Study room", "学习室")) {
          NavigationLink {
            DictionaryView()
          } label: {
            Image(systemName: "magnifyingglass").iconButton()
          }.accessibilityLabel(tr("Dictionary", "词典"))
        }
        HStack(spacing: 10) {
          Button {
            s.startRound(due)
          } label: {
            VStack(alignment: .leading, spacing: 9) {
              Image(systemName: "arrow.clockwise")
              Text(tr("Review", "复习")).font(.book(.title3))
              Text(tr("\(due.count) due", "待复习 \(due.count) 题")).font(.footnote)
            }.panel(.apricot)
          }.disabled(due.isEmpty)
          Button {
            s.startRound(new)
          } label: {
            VStack(alignment: .leading, spacing: 9) {
              Image(systemName: "rectangle.stack.badge.plus")
              Text(tr("New words", "学习新词")).font(.book(.title3))
              Text("\(s.learned) / \(s.dailyLimit)").font(.footnote)
            }.panel(.mist)
          }.disabled(new.isEmpty)
        }.buttonStyle(.plain)
        HStack {
          Text(tr("Daily list", "每日词库")).font(.subheadline.weight(.medium))
          Spacer()
          Picker(
            tr("Daily list", "每日词库"), selection: Binding(get: { daily }, set: { s.setSource($0) })
          ) {
            ForEach(s.listKeys, id: \.self) { key in Text(s.listName(key)).tag(key) }
          }.pickerStyle(.menu).accessibilityIdentifier("daily-list")
        }
        FocusDetail()
        if new.isEmpty && s.learned < s.dailyLimit {
          Text(tr("No new words here. Choose another list.", "此词库已没有新词，请切换词库。")).font(.footnote)
        }
        TutorBar(
          request: tr("I want to learn vocabulary about ", "我想学这些领域的词："),
          label: tr("Change my focus", "调整学习重点"))
        LessonQueue()
        SectionTitle(tr("Free practice", "自由练习"))
        if !s.todayWords.isEmpty {
          Button(tr("Practise today’s words", "练习今日所学")) { group = "today" }.buttonStyle(Primary())
            .accessibilityIdentifier("practice-today")
        }
        VStack(alignment: .leading, spacing: 12) {
          Picker(tr("Study from", "练习范围"), selection: $group) {
            Text(tr("Today’s words", "今日所学")).tag("today")
            ForEach(s.listKeys.filter { $0.hasPrefix("list/") }, id: \.self) { key in
              Text(s.listName(key)).tag(key)
            }
            Text(tr("Core conversations", "核心对话")).tag("focus")
            Text(tr("My additions", "我的材料")).tag("personal")
            Text(tr("Saved", "收藏")).tag("saved")
            Text(tr("Missed", "错题")).tag("missed")
            Text(tr("American slang & expressions", "美式俚语与表达")).tag("slang")
            Text(tr("General English", "通用英语")).tag("general")
            Text("IELTS").tag("ielts")
            Text("TOEFL").tag("toefl")
            Text("AI").tag("ai")
            Text(tr("Topic", "按主题")).tag("topic")
            Text(tr("All", "全部")).tag("all")
          }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
          if group == "topic" {
            Picker(tr("Topic", "主题"), selection: $topic) {
              Text(tr("Choose a topic", "选择主题")).tag("")
              ForEach(Set(s.catalog.compactMap(\.topic)).sorted(), id: \.self) { Text($0).tag($0) }
            }
          }
          Toggle(tr("Shuffle", "随机顺序"), isOn: $shuffle).tint(.sea)
          Text(
            tr(
              list.count == 1 ? "1 entry" : "\(list.count) entries, up to 10 per round",
              "\(list.count) 条内容，每轮最多 10 题")
          )
          .font(.footnote).foregroundStyle(.secondary)
        }.panel()
        if list.isEmpty {
          Text(tr("No matching entries. Try another collection.", "没有匹配内容，请更换词库。")).panel(.butter)
        } else {
          LazyVStack(spacing: 11) {
            ForEach(Mode.allCases) { mode in
              if list.contains(where: mode.supports) {
                Button {
                  let candidates = shuffle ? list.shuffled() : list
                  s.startRound(
                    candidates.lazy.filter(mode.supports).prefix(shuffle ? 10 : candidates.count)
                      .map {
                        TaskCard(item: $0, mode: mode)
                      })
                } label: {
                  Line(icon: mode.icon, title: mode.name, detail: "").panel()
                }.buttonStyle(.plain).accessibilityIdentifier("mode-\(mode.rawValue)")
              }
            }
          }
        }
      }.padding(.horizontal, 20).padding(.bottom, 30)
    }.canvas().toolbar(.hidden, for: .navigationBar)
  }
}
struct Drill: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  @Environment(\.dismiss) var dismiss
  @State var round: Round
  @State var offset = 0
  @State var wrong = [TaskCard]()
  @State var submitted = [Attempt]()
  @State var previous = false
  var body: some View {
    NavigationStack {
      VStack(spacing: 12) {
        ProgressView(value: Double(offset), total: Double(max(1, round.cards.count))).padding(
          .horizontal, 20)
        if round.cards.indices.contains(offset) {
          let card = round.cards[offset]
          Exercise(card: card) { rating in
            guard round.cards.indices.contains(offset), round.cards[offset].id == card.id else {
              return
            }
            if let a = s.data.attempts.last { submitted.append(a) }
            if rating == 1 { wrong.append(card) }
            audio.stop()
            offset += 1
          }.id(offset)
        } else {
          Spacer()
          Image(systemName: "checkmark.seal.fill").font(.system(size: 60)).foregroundStyle(
            Color.sea)
          Text(tr("Round complete", "本轮已完成")).font(.book(.largeTitle))
          Text(
            tr(
              "\(offset) completed, \(wrong.count) to revisit",
              "完成 \(offset) 题，需重练 \(wrong.count) 题"))
          Spacer()
          if !round.remaining.isEmpty {
            Button(tr("Next round", "下一轮")) {
              round.cards = Array(round.remaining.prefix(10))
              round.remaining = Array(round.remaining.dropFirst(10))
              submitted = []
              offset = 0
              wrong = []
            }.buttonStyle(Primary()).padding(.horizontal)
          }
          if !wrong.isEmpty {
            Button(tr("Practise again", "重练错题")) {
              submitted = []
              round.cards = wrong
              wrong = []
              offset = 0
            }.buttonStyle(Primary(light: true)).padding(.horizontal)
          }
          Button(tr("Done", "完成")) { dismiss() }.buttonStyle(Primary()).padding()
        }
      }.canvas().navigationTitle("\(min(offset+1,round.cards.count)) / \(round.cards.count)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button {
              dismiss()
            } label: {
              Image(systemName: "xmark")
            }.accessibilityLabel(tr("Close", "关闭"))
          }
          if !submitted.isEmpty {
            ToolbarItem(placement: .topBarLeading) {
              Button {
                audio.stop()
                previous = true
              } label: {
                Image(systemName: "arrow.uturn.backward")
              }.accessibilityLabel(tr("Previous question", "上一题")).accessibilityIdentifier(
                "previous")
            }
          }
          if round.cards.indices.contains(offset) {
            ToolbarItem(placement: .primaryAction) { Star(item: round.cards[offset].item) }
          }
        }
    }.onDisappear { audio.stop() }.sheet(isPresented: $previous) {
      NavigationStack {
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            ForEach(submitted.reversed()) { a in
              VStack(alignment: .leading, spacing: 12) {
                Text(a.mode.name).font(.caption.bold()).foregroundStyle(Color.sea)
                Text(a.question ?? a.title).font(.book())
                if let r = a.response, !r.isEmpty { Text(tr("Your answer: ", "你的回答为 ") + r) }
                Text(a.answer ?? a.title).font(.headline)
                Label(ratingName(a.rating), systemImage: "clock")
              }.panel()
            }
          }.padding()
        }.canvas().navigationTitle(tr("Previous answers", "回看答案")).navigationBarTitleDisplayMode(
          .inline
        ).toolbar { Close() }
      }
    }
  }
}
struct Star: View {
  @EnvironmentObject var s: Store
  let item: Material
  var body: some View {
    Button {
      s.bookmark(item)
    } label: {
      Image(systemName: s.data.saved.contains(item.id) ? "bookmark.fill" : "bookmark").frame(
        minWidth: 44, minHeight: 44)
    }.accessibilityLabel(tr("Bookmark", "收藏"))
  }
}
struct Exercise: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  let card: TaskCard
  var next: (Int) -> Void
  @State var input = ""
  @State var shown = false
  @State var wrong = false
  @State var choices = [String]()
  @State var questionContext = false
  @State var note = false
  @FocusState var focused: Bool
  var m: Material { card.item }
  var prompt: String {
    switch card.mode {
    case .recall: return m.clue
    case .dictation: return tr("Listen and spell the word.", "听音并拼写单词。")
    case .listen: return tr("Listen and recall the meaning.", "听音并回想词义。")
    case .gap: return m.gap ?? m.title
    case .dialogue: return m.opener ?? m.title
    default: return m.title
    }
  }
  var expected: String {
    switch card.mode {
    case .choice: return m.clue
    case .meaning, .listen: return m.definition
    case .dialogue: return m.reply ?? m.firstExample
    default: return m.title
    }
  }
  func submit(_ value: String?) {
    guard !shown else { return }
    focused = false
    if let value { input = value }
    if let value, value.answerKey != expected.answerKey {
      guard s.record(card, 1, question: prompt, response: value, answer: expected, correct: false)
      else { return }
      wrong = true
    }
    shown = true
  }
  func advance(_ r: Int) {
    if wrong
      || s.record(
        card, r, question: prompt, response: input.isEmpty ? nil : input, answer: expected,
        correct: input.isEmpty ? nil : true)
    {
      next(r)
    }
  }
  var body: some View {
    ScrollView {
      VStack(spacing: 20) {
        Text(card.mode.name.uppercased()).font(.caption.bold()).tracking(1.5).foregroundStyle(
          Color.sea)
        Text(prompt).font(.book(prompt.count < 16 ? .largeTitle : .title2)).multilineTextAlignment(
          .center
        ).padding(.vertical, 18)
        if ![Mode.gap, .recall].contains(card.mode) || shown {
          Button {
            audio.play(card.mode == .dialogue ? prompt : m.title)
          } label: {
            Label(tr("Listen", "朗读"), systemImage: "speaker.wave.2.fill").padding(.horizontal, 18)
              .frame(minHeight: 46).background(Color.foam, in: Capsule())
          }
        }
        if !shown {
          if [.gap, .dictation].contains(card.mode) {
            TextField(tr("Your answer", "输入答案"), text: $input).focused($focused)
              .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.done)
              .onSubmit { if !input.clean.isEmpty { submit(input) } }.panel()
          }
          if card.mode == .choice {
            ForEach(choices, id: \.self) { option in
              Button {
                submit(option)
              } label: {
                Text(option).multilineTextAlignment(.leading).panel()
              }.buttonStyle(.plain)
            }
          }
          if card.mode == .dialogue {
            Text(tr("Say your reply aloud before checking.", "先开口回答，再看示范。")).foregroundStyle(
              .secondary)
          }
        } else {
          VStack(alignment: .leading, spacing: 11) {
            if !input.isEmpty {
              Label(
                wrong ? tr("Your answer: ", "你的答案为 ") + input : tr("Correct", "回答正确"),
                systemImage: wrong ? "xmark.circle" : "checkmark.circle"
              ).foregroundStyle(wrong ? .orange : .green)
            }
            if prompt != m.title { Text(m.title).font(.book(.title)) }
            Definition(m: m)
            if let ex = card.mode == .dialogue ? (m.reply ?? m.example) : m.example {
              Button {
                audio.play(ex)
              } label: {
                Label(ex, systemImage: "speaker.wave.2").multilineTextAlignment(.leading).font(
                  .system(.body, design: .serif)
                ).lineSpacing(5)
              }
            }
            if let tip = m.tip {
              DisclosureGroup(tr("Usage", "用法提示")) { Text(tip).font(.footnote) }
            }
            if wrong {
              Text(
                tr("Recorded as Unknown. Review on ", "已按忘记记录，复习日期为 ")
                  + (s.data.memory[card.id]?.due ?? "")
              ).font(.footnote)
            }
          }.panel()
          HStack {
            Button {
              note = true
            } label: {
              Label(tr("Note", "笔记"), systemImage: "square.and.pencil")
            }
            Spacer()
            Button {
              questionContext = true
            } label: {
              Label(tr("Ask Agent", "问 Agent"), systemImage: "bubble.left")
            }
          }.frame(minHeight: 44)
        }
      }.padding(20)
    }.scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom) {
        Group {
          if shown {
            if wrong {
              Button(tr("Next", "下一题")) { advance(1) }.buttonStyle(Primary())
            } else {
              HStack(spacing: 8) {
                ForEach(1...3, id: \.self) { r in
                  let due = s.project(card, r).due
                  Button {
                    advance(r)
                  } label: {
                    VStack(spacing: 4) {
                      Text(ratingName(r)).font(.headline)
                      Text(String(due.suffix(5))).font(.caption.monospacedDigit())
                    }.frame(maxWidth: .infinity, minHeight: 62).foregroundStyle(
                      r == 3 ? Color.navy : Color.ink
                    ).background(
                      r == 3 ? Color.leaf : r == 1 ? Color.apricot : Color.lilac,
                      in: RoundedRectangle(cornerRadius: 16))
                  }.accessibilityIdentifier("rate-\(r)")
                }
              }
            }
          } else if [.gap, .dictation].contains(card.mode) {
            Button(input.clean.isEmpty ? tr("I don’t know", "不会") : tr("Check answer", "检查答案")) {
              submit(input)
            }.buttonStyle(Primary())
          } else if card.mode != .choice {
            Button(tr("Show answer", "查看答案")) { submit(nil) }.buttonStyle(Primary())
              .accessibilityIdentifier("reveal")
          }
        }.padding(.horizontal, 20).padding(.vertical, 10).background(Color.paper)
      }
      .onAppear {
        if card.mode == .choice {
          let correct = m.clue
          var options = [correct]
          for other in s.catalog.shuffled()
          where other.kind == .word && other.id != m.id {
            let distractor = other.clue
            if distractor.hasHan != correct.hasHan
              || options.contains(where: { $0.key == distractor.key })
              || distractor.localizedCaseInsensitiveContains(m.title)
            {
              continue
            }
            options.append(distractor)
            if options.count == 3 { break }
          }
          choices = options.shuffled()
        }
        if [.dictation, .listen].contains(card.mode) { audio.play(m.title) }
      }
      .sheet(isPresented: $questionContext) { Ask(item: m) }
      .sheet(isPresented: $note) { Note(item: m) }
  }
}

extension String {
  var answerKey: String {
    key.replacingOccurrences(of: "’", with: "'").trimmingCharacters(
      in: CharacterSet(charactersIn: ".,!?。，！？"))
  }
  var hasHan: Bool { unicodeScalars.contains { (0x3400...0x9fff).contains($0.value) } }
}

extension Material {
  var clue: String {
    let pattern =
      "(?i)(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for: title) + "(?![a-z0-9])"
    for text in [definition, body] where text.range(of: pattern, options: .regularExpression) == nil
    {
      return text
    }
    return gap
      ?? definition.replacingOccurrences(of: pattern, with: "____", options: .regularExpression)
  }
  var definition: String {
    if Preferences.current.string(forKey: "language") != "zh", let hint, !hint.clean.isEmpty,
      hint.key != title.key
    {
      return hint
    }
    return body
  }
}
struct Definition: View {
  let m: Material
  var body: some View {
    Text(m.definition).font(.headline).lineSpacing(4)
    if let h = m.hint, h != m.body {
      if m.definition == h {
        DisclosureGroup(tr("Translation", "翻译")) { Text(m.body).padding(.top, 6) }.font(
          .subheadline)
      } else {
        Text(h).foregroundStyle(.secondary)
      }
    }
  }
}
