import AVFoundation
import SwiftUI

@MainActor final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
  let synth = AVSpeechSynthesizer()
  @Published var playing = false
  @Published var paused = false
  @Published var position = 0
  var current: AVSpeechUtterance?
  var lines = [String]()
  var rate: Float = 1, single = false
  override init() {
    super.init()
    synth.delegate = self
    synth.usesApplicationAudioSession = false
  }
  func play(_ text: String) { play([text], from: 0, speed: 1) }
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
    v.voice = AVSpeechSynthesisVoice(
      language: UserDefaults.standard.string(forKey: "accent") ?? "en-US")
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
  case 1: return tr("Again", "忘记")
  case 2: return tr("Hard", "费力")
  default: return tr("Good", "熟悉")
  }
}
struct Practice: View {
  @EnvironmentObject var s: Store
  @State var group = "focus"
  @State var topic = ""
  @State var shuffle = true
  var words: [Material] {
    if let words = s.groups[group] {
      return words.compactMap { s.terms[$0.key].flatMap { s.index[$0] } }
    }
    switch group {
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
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        PageHeader(tr("Practice", "练习"), tr("Study room", "学习室")) {
          NavigationLink {
            DictionaryView()
          } label: {
            Image(systemName: "magnifyingglass").iconButton()
          }.accessibilityLabel(tr("Dictionary", "词典"))
        }
        if !s.due.isEmpty {
          Button {
            s.startRound(s.due)
          } label: {
            Line(
              icon: "clock.arrow.circlepath", title: tr("Review due", "到期复习"),
              detail: tr("\(s.due.count) exercises", "\(s.due.count) 道题")
            ).panel(.butter)
          }.buttonStyle(.plain)
        }
        SectionTitle(tr("Free practice", "自由练习"))
        VStack(alignment: .leading, spacing: 12) {
          Picker(tr("Study from", "练习范围"), selection: $group) {
            Text(tr("Core conversations", "核心对话")).tag("focus")
            Text(tr("My additions", "我的材料")).tag("personal")
            Text(tr("Saved", "收藏")).tag("saved")
            Text(tr("Missed", "错题")).tag("missed")
            Text(tr("US expressions", "美式表达")).tag("slang")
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
          Text(tr("\(list.count) entries · Up to 10 per round", "\(list.count) 条内容，每轮最多 10 题"))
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
                    candidates.lazy.filter(mode.supports).prefix(10).map {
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
  var body: some View {
    NavigationStack {
      VStack(spacing: 12) {
        ProgressView(value: Double(offset), total: Double(max(1, round.cards.count))).padding(
          .horizontal, 20)
        if round.cards.indices.contains(offset) {
          let card = round.cards[offset]
          Exercise(card: card) { rating in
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
              "\(offset) completed · \(wrong.count) to revisit",
              "完成 \(offset) 题，需重练 \(wrong.count) 题"))
          Spacer()
          if !wrong.isEmpty {
            Button(tr("Practise again", "重练错题")) {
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
          if round.cards.indices.contains(offset) {
            ToolbarItem(placement: .primaryAction) { Star(item: round.cards[offset].item) }
          }
        }
    }.onDisappear { audio.stop() }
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
    case .recall: return m.body
    case .dictation: return tr("Listen and spell the word.", "听音并拼写单词。")
    case .listen: return tr("Listen and recall the meaning.", "听音并回想词义。")
    case .gap: return m.gap ?? m.title
    case .dialogue: return m.opener ?? m.title
    default: return m.title
    }
  }
  var expected: String {
    switch card.mode {
    case .choice, .meaning, .listen: return m.body
    case .dialogue: return m.reply ?? m.firstExample
    default: return m.title
    }
  }
  func submit(_ value: String?) {
    guard !shown else { return }
    focused = false
    if let value { input = value }
    if let value, value.key != expected.key {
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
            Text(m.body).font(.headline)
            if let h = m.hint, h != m.body { Text(h).foregroundStyle(.secondary) }
            if let ex = card.mode == .dialogue ? (m.reply ?? m.example) : m.example {
              Button {
                audio.play(ex)
              } label: {
                Label(ex, systemImage: "speaker.wave.2").multilineTextAlignment(.leading).font(
                  .system(.body, design: .serif)
                ).lineSpacing(5)
              }
            }
            if let tip = m.tip { Text(tip).font(.footnote) }
            if wrong {
              Text(
                tr("Recorded as Again. Review on ", "已按忘记记录，复习日期为 ")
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
                      r == 3 ? Color.white : Color.sea
                    ).background(
                      r == 3 ? Color.navy : r == 1 ? Color.butter : Color.foam,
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
          var options = [m.body]
          for other in s.catalog.shuffled()
          where other.kind == .word && !options.contains(other.body) {
            options.append(other.body)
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
