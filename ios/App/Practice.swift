import AVFoundation
import SwiftUI

@MainActor final class SpeechCursor: ObservableObject {
  @Published var words = 0
}

@MainActor final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
  let synth = AVSpeechSynthesizer()
  let cursor = SpeechCursor()
  @Published var playing = false
  @Published var paused = false
  @Published var position = 0
  var current: AVSpeechUtterance?
  var sample: AVSpeechSynthesisVoice?
  private func selectedVoice(_ id: String?) -> AVSpeechSynthesisVoice? {
    guard let id, !id.isEmpty else { return nil }
    return AVSpeechSynthesisVoice(identifier: id)
  }
  func preview(_ id: String, _ accent: String) {
    sample = selectedVoice(id) ?? AVSpeechSynthesisVoice(language: accent)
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
    #if DEBUG
    // Gallery UI automation can land on a listen-first card. Keep the silent run local to this test.
    if ProcessInfo.processInfo.arguments.contains("-silent-gallery-test") || ProcessInfo.processInfo.arguments.contains("-silent-study-test") { return }
    #endif
    guard lines.indices.contains(position) else {
      stop()
      return
    }
    cursor.words = 0
    let v = AVSpeechUtterance(string: lines[position])
    v.voice = sample ?? selectedVoice(Preferences.current.string(forKey: "voiceID"))
      ?? AVSpeechSynthesisVoice(language: Preferences.current.string(forKey: "accent") ?? "en-US")
    v.rate = 0.48 * rate
    current = v
    playing = true
    paused = false
    synth.speak(v)
  }
  func toggle() {
    guard playing else { return }
    if paused {
      if current != nil && synth.continueSpeaking() {
        paused = false
      } else {
        current = nil
        synth.stopSpeaking(at: .immediate)
        speak()
      }
      return
    }
    // Rapid sentence changes can leave the next utterance queued, before
    // AVSpeechSynthesizer accepts pause. Cancel it and resume this sentence.
    if !synth.pauseSpeaking(at: .immediate) {
      current = nil
      synth.stopSpeaking(at: .immediate)
    }
    paused = true
  }
  func stop() {
    current = nil
    playing = false
    paused = false
    synth.stopSpeaking(at: .immediate)
  }
  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
    utterance: AVSpeechUtterance
  ) {
    Task { @MainActor in
      guard self.current === utterance,
        let spoken = Range(range, in: utterance.speechString)
      else { return }
      self.cursor.words =
        utterance.speechString[..<spoken.upperBound]
        .split(whereSeparator: \.isWhitespace).count
    }
  }
  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    Task { @MainActor in
      guard self.current === utterance else { return }
      if self.paused {
        self.current = nil
        return
      }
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

// Eight cubic segments match the paper cutout at any size.
struct StudyPaperShape: Shape {
  func path(in rect: CGRect) -> Path {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
    }
    var path = Path()
    path.move(to: p(0.5, 0))
    path.addCurve(to: p(0.896, 0.081), control1: p(0.69, 0), control2: p(0.81, 0.003))
    path.addCurve(to: p(1, 0.5), control1: p(0.989, 0.165), control2: p(1, 0.29))
    path.addCurve(to: p(0.896, 0.919), control1: p(1, 0.71), control2: p(0.989, 0.835))
    path.addCurve(to: p(0.5, 1), control1: p(0.81, 0.997), control2: p(0.69, 1))
    path.addCurve(to: p(0.104, 0.919), control1: p(0.31, 1), control2: p(0.19, 0.997))
    path.addCurve(to: p(0, 0.5), control1: p(0.011, 0.835), control2: p(0, 0.71))
    path.addCurve(to: p(0.104, 0.081), control1: p(0, 0.29), control2: p(0.011, 0.165))
    path.addCurve(to: p(0.5, 0), control1: p(0.19, 0.003), control2: p(0.31, 0))
    path.closeSubpath()
    return path
  }
}

struct InkWordCard: View {
  let item: Material
  let speak: () -> Void
  @EnvironmentObject private var store: Store
  @AppStorage(PhotoAgent.automatic, store: Preferences.current) private var online = false
  @AppStorage(PhotoAgent.refresh, store: Preferences.current) private var version = 0

  @AppStorage(CardService.enabled, store: Preferences.current) private var useServer = false
  @AppStorage(CardService.address, store: Preferences.current) private var server = ""
  private struct FaceID: Hashable {
    let server: String
    let item: Material
    let brief: PhotoBrief?
    let remote: Bool
    let version: Int
    let review: Bool
  }
  var body: some View {
    let brief = store.photoBrief(item)
    let resolve = brief.map { $0.bundled != nil || online && !$0.localOnly } ?? false
    let review = store.first[item.id] != nil || store.data.memory[Memory.key(item.id, .meaning)] != nil
    let endpoint = useServer && !Preferences.current.bool(forKey: PhotoBrief.hiddenKey(item)) ? server : ""
    WordFace(item: item, speak: speak, resolve: resolve, review:review,
             scene:brief?.subject == "scene" ? brief : nil, server: endpoint)
      .id(FaceID(server: endpoint, item: item, brief: brief, remote: online, version: version, review:review))
  }
}

// A new face owns both the dictionary result and its image. Switching words,
// turning off online photos or hiding a result discards the previous state.
private struct WordFace: View {
  let item: Material
  let speak: () -> Void
  let resolve: Bool
  let review: Bool
  let scene:PhotoBrief?
  let server: String
  @State private var remotePicture: CardService.Picture?
  @EnvironmentObject private var store:Store
  @State private var sceneFrame:PhotoFrame?
  @State private var cue = ""
  @State private var requested = false
  @State private var entry: DictionaryEntry?
  @State private var photo: PhotoCredit?
  @Environment(\.dynamicTypeSize) private var type
  private var partOfSpeech: String? {
    // The dictionary orders senses by headword, not by the current example.
    guard let entry else { return nil }
    let names = ["n": "noun", "v": "verb", "a": "adjective", "s": "adjective", "r": "adverb"]
    let kinds = Set(entry.senses.compactMap { line in
      line.split(separator: ".").first.flatMap { names[String($0)] }
    })
    return kinds.count == 1 ? kinds.first : nil
  }
  private var headword: some View {
    let size: CGFloat = item.title.count < 9 ? 88 : item.title.count < 18 ? 57 : 36
    let long = type.isAccessibilitySize || item.title.count > 18
    return VStack(spacing: 0) {
      Text(item.title).font(InkUI.read(size)).tracking(-size * 0.038)
        .lineLimit(long ? nil : 1).minimumScaleFactor(0.4)
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
      HStack(spacing: 9) {
        if let entry, !entry.phon.isEmpty {
          Text("/" + entry.phon + "/").font(.body).minimumScaleFactor(0.75)
        }
        if let partOfSpeech {
          if entry?.phon.isEmpty == false { Circle().frame(width: 3, height: 3).opacity(0.6) }
          Text(partOfSpeech).font(.editorial(19, italic: true))
        }
        Button(action: speak) {
          Image(systemName: "speaker.wave.2").font(.body.weight(.medium))
            .frame(width: 44, height: 44).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(tr("Listen", "朗读"))
      }.padding(.top, -5)
    }
    .foregroundStyle(Color.adaptive(0x17354c, 0xe4f4ff))
  }
  var body: some View {
    let long = type.isAccessibilitySize || item.title.count > 18
    let bare = item.firstExample.clean.isEmpty
    let visible = remotePicture != nil || (photo != nil && (!review || requested))
    ZStack {
      if !visible {
        VStack(spacing: 15) {
          headword
          if review && photo != nil {
            Button {
              requested = true
            } label: {
              Label(tr("Photo hint", "看图提示"), systemImage: "photo")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                .padding(.horizontal,16).frame(minHeight:44)
                .background(Color.sheet, in:Capsule())
                .overlay(Capsule().strokeBorder(Color.ink.opacity(0.1)))
                .shadow(color:.black.opacity(0.06),radius:3,y:2)
            }.buttonStyle(.plain).accessibilityIdentifier("word-photo-hint")
          }
        }.padding(.horizontal, 26).padding(.vertical, 40)
          .frame(maxWidth: 370, minHeight: bare ? 296 : 264)
          .background(InkPaper(color: InkUI.blue, radius: 58))
          .padding(.top, bare ? 48 : 24)
      } else {
        VStack(spacing: 0) {
          headword
          if let remotePicture {
            SceneStrip(frame: remotePicture.frame, cue: remotePicture.cue, line: remotePicture.line)
              .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 26)
          } else if let frame = sceneFrame {
            SceneStrip(frame:frame,cue:cue,line:store.realLine(item)).padding(.horizontal,store.realLine(item) == nil ? 25 : 10).padding(.top,6).padding(.bottom,24)
            Color.clear.frame(height:0).accessibilityElement(children:.ignore)
              .accessibilityIdentifier("word-photo-visible-" + item.id)
          } else {
            Spacer(minLength: long ? 128 : 100)
          }
        }.padding(.top, 38).padding(.horizontal, 28)
          .frame(maxWidth: .infinity, alignment: .top)
          .background {
            InkPaper(color: InkUI.blue, radius: 0)
              .overlay(
                LinearGradient(
                  colors: [.white.opacity(0.21), .clear], startPoint: .topLeading,
                  endPoint: .bottomTrailing))
          }.clipShape(StudyPaperShape())
          .shadow(color: .black.opacity(0.055), radius: 2, y: 2)
          .modifier(CardProportion(expands: long || scene != nil || remotePicture != nil)).frame(maxWidth: 370)
      }
    }
    // Leave the resolver mounted during the compact -> illustrated transition.
    // A missing or rejected photo never occupies space on the face.
    .overlay {
      if resolve && scene == nil && remotePicture == nil {
        GeometryReader { proxy in
          PhotoPlate(item: item, caption: $photo)
            .frame(height: min(212, proxy.size.height * 0.56))
            .mask {
              LinearGradient(
                stops: [
                  .init(color: .clear, location: 0),
                  .init(color: .black.opacity(0.08), location: 0.14),
                  .init(color: .black.opacity(0.74), location: 0.31),
                  .init(color: .black, location: 0.48),
                ], startPoint: .top, endPoint: .bottom)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }.clipShape(StudyPaperShape()).opacity(visible ? 1 : 0)
          .allowsHitTesting(false)
          .accessibilityHidden(!visible)
          .overlay {
            if visible {
              Color.clear.accessibilityElement(children:.ignore)
                .accessibilityLabel(tr("Word photo","单词配图")).accessibilityIdentifier("word-photo-visible-" + item.id)
                .allowsHitTesting(false)
            }
          }
      }
    }
    .task(id: server) {
      guard !server.isEmpty, store.realLine(item) == nil else { return }
      let prefs = Preferences.current
      let sources = prefs.stringArray(forKey: SpokenArchive.key) ?? SpokenArchive.allChoices
      guard let result = try? await CardService.shared.picture(for: item, server: server, sources: sources),
        !Task.isCancelled, prefs.bool(forKey: CardService.enabled),
        !prefs.bool(forKey: PhotoBrief.hiddenKey(item)) else { return }
      remotePicture = result
    }
    .task(id:scene) {
      guard let scene,WordPhotos.enabled,
        let record = store.wordArt[WordPhotos.key(item,store.interests,store.today)],
        let frame = await PhotoAgent.shared.local(scene,remote:true),
        frame.credit.id == record.approvedID, !Task.isCancelled, WordPhotos.enabled
      else {return}
      cue = record.sceneCue ?? ""
      if let text = record.printed {cue = tr("On screen · ","画面文字 · ") + text + "\n" + cue}
      sceneFrame = frame
      photo = frame.credit
    }
    .task(id: item.title) {
      let e = DictionaryEntry.find(item.title)
      entry = e?.word.key == item.title.key ? e : nil
    }
  }
}

private struct CardProportion: ViewModifier {
  let expands: Bool
  @ViewBuilder func body(content: Content) -> some View {
    if expands { content } else { content.aspectRatio(1, contentMode: .fit) }
  }
}
struct InkExample: View {
  let item: Material
  var body: some View {
    if !item.firstExample.clean.isEmpty {
      StudyText(
        item.firstExample, source: item.title, size: 25, centered: true, highlight: item.title
      )
      .frame(maxWidth: .infinity)
    }
  }
}

// The four desktop activities share a pool, not a grade. A new day is built
// from actual study history and scheduled words. No sample progress is written.
enum PracticeActivity: String, CaseIterable, Identifiable {
  case choice, gap, dictation, speak
  var id: String { rawValue }
  var mode: Mode {
    switch self {
    case .choice: return .choice
    case .gap: return .gap
    case .dictation: return .dictation
    case .speak: return .recall
    }
  }
  var label: String {
    switch self {
    case .choice: return tr("Choose", "选择")
    case .gap: return tr("Fill in", "填空")
    case .dictation: return tr("Dictation", "听写")
    case .speak: return tr("Speak", "口语")
    }
  }
  var capacity: Int {
    switch self {
    case .choice: return 10
    case .gap: return 8
    case .dictation: return 4
    case .speak: return 2
    }
  }
  var usesSentence: Bool { self == .choice || self == .gap }
  var heading: String {
    switch self {
    case .choice: return tr("Choose the best fit", "选择最合适的表达")
    case .gap: return tr("Fill in the gap", "补全句子")
    case .dictation: return tr("Listen and spell", "听音拼写")
    case .speak: return tr("Which expression fits?", "这个意思用英语怎么说？")
    }
  }
}

private struct PracticePrompt {
  let item: Material
  let activity: PracticeActivity
  var id: String { Memory.key(item.id, activity.mode) }
  private var mask: String {
    "(?i)(?<![a-z])" + NSRegularExpression.escapedPattern(for: item.title) + "(?![a-z])"
  }
  var sentence: String {
    guard activity.usesSentence else { return item.firstExample }
    let lines = (item.example ?? "").components(separatedBy: .newlines)
      .filter { $0.range(of: mask, options: .regularExpression) != nil }
    return activity == .gap && lines.count > 1 ? lines[1] : lines.first ?? item.firstExample
  }
  var question: String {
    switch activity {
    case .choice, .gap:
      return sentence.replacingOccurrences(of: mask, with: "______", options: .regularExpression)
    case .speak: return item.clue
    case .dictation: return activity.heading
    }
  }

  // Distractors are sampled once per question and stay in place across lookups.
  func choices(from pool: [Material]) -> [String] {
    var seen: Set<String> = [item.title.answerKey]
    var same = [String]()
    var other = [String]()
    let line = sentence
    for m in pool where (m.topic == item.topic || other.count < 30) && m.isTerm && m.id != item.id {
      let key = m.title.answerKey
      guard !key.isEmpty, m.title.count <= 42, seen.insert(key).inserted,
        line.range(of: m.title, options: [.caseInsensitive, .diacriticInsensitive]) == nil
      else { continue }
      if m.topic == item.topic {
        same.append(m.title)
        if same.count >= 20 { break }
      } else if other.count < 30 {
        other.append(m.title)
      }
    }
    return ([item.title] + Array((same.shuffled() + other.shuffled()).prefix(3))).shuffled()
  }
}

private struct PracticeDraft {
  var input = ""
  var revealed = false
  var usedHint = false
  var didPlay = false
  var choices: [String] = []
  var wordRating: Int?
  var wordOpen = false
}

struct PracticeDay {
  var tasks: [PracticeActivity: [String]] = [:]
  var finished: [PracticeActivity: Set<String>] = [:]
  var lastSpoken: String?
  var next: PracticeActivity? {
    PracticeActivity.allCases.first { pending($0) != nil }
  }
  func pending(_ kind: PracticeActivity) -> String? {
    tasks[kind]?.first { finished[kind]?.contains($0) != true }
  }
  func progress(_ kind: PracticeActivity) -> String {
    "\(finished[kind]?.count ?? 0)/\(tasks[kind]?.count ?? 0)"
  }
  @MainActor init(_ s: Store) {
    var ordered = [Material]()
    var seen = Set<String>()
    func add(_ m: Material) {
      guard m.isTerm, seen.insert(m.id).inserted else { return }
      ordered.append(m)
    }
    for a in s.data.attempts where a.day == s.today && a.practiceOnly == true {
      guard let m = s.index[a.item],
        let k = PracticeActivity.allCases.first(where: { $0.mode == a.mode })
      else { continue }
      add(m)
      finished[k, default: []].insert(m.id)
      if k == .speak { lastSpoken = m.id }
    }
    if let mac = s.data.mac, mac.day == s.today, !mac.tasks.isEmpty {
      for kind in PracticeActivity.allCases {
        let ids = (mac.tasks[kind.rawValue] ?? []).filter { s.index[$0] != nil }
        tasks[kind] = ids
        let done = ids.prefix(max(0, mac.positions[kind.rawValue] ?? 0))
        finished[kind, default: []].formUnion(done)
        if kind == .speak, lastSpoken == nil { lastSpoken = done.last }
      }
      return
    }
    for m in s.todayWords { add(m) }
    for card in s.due { add(card.item) }
    for card in s.schedule.cards { add(card.item) }
    if ordered.isEmpty {
      for a in s.data.attempts.reversed() where a.day == s.today {
        if let m = s.index[a.item] { add(m) }
      }
    }
    for k in PracticeActivity.allCases {
      let done = finished[k] ?? []
      let candidates = ordered.lazy.filter { m in
        guard !done.contains(m.id) else { return false }
        if k.usesSentence { return m.gap != nil }
        if k == .speak { return !m.clue.clean.isEmpty && m.clue.clean != "____" }
        return true
      }
      let pending = Array(candidates.prefix(max(0, k.capacity - done.count)).map(\.id))
      tasks[k] = done.sorted() + pending
    }
  }
  fileprivate mutating func finish(_ q: PracticePrompt) {
    finished[q.activity, default: []].insert(q.item.id)
    if q.activity == .speak { lastSpoken = q.item.id }
  }
}

extension Store {
  // Keep the sentence attempt and the optional meaning judgement in a single
  // archive edit. A failed save leaves the draft and both schedules untouched.
  fileprivate func gradePractice(_ question: PracticePrompt, draft: PracticeDraft, rating: Int)
    -> Bool
  {
    let m = question.item
    let kind = question.activity
    guard index[m.id] == m else {
      error = tr("This material changed. Reopen the exercise.", "材料已更改，请重新打开练习。")
      return false
    }
    guard draft.revealed, (1...3).contains(rating) else { return false }
    let spoken = kind == .speak
    let answer = draft.input.clean
    let card = TaskCard(item: m, mode: kind.mode)
    let meaning = TaskCard(item: m, mode: .meaning)
    let mark = kind.usesSentence ? draft.wordRating : nil
    var attempt = Attempt(
      item: m.id, day: today, mode: card.mode, rating: rating, title: m.title,
      question: question.question, response: spoken || answer.isEmpty ? nil : answer,
      answer: m.title,
      correct: spoken ? nil : answer.answerKey == m.title.answerKey)
    attempt.practiceOnly = true
    attempt.usedHint = draft.usedHint
    let ok = edit { db in
      db.attempts.append(attempt)
      db.memory[card.id] = project(card, rating)
      if let mark {
        db.memory[meaning.id] = project(meaning, mark)
        db.attempts.append(
          Attempt(
            item: m.id, day: today, mode: .meaning, rating: mark, title: m.title,
            question: m.title, response: nil, answer: m.definition, correct: nil))
        db.learner?.encountered.removeAll { $0 == m.id }
      }
    }
    if ok && mark != nil { rebuild() }
    return ok
  }
}

struct Practice: View {
  @EnvironmentObject private var s: Store
  @EnvironmentObject private var audio: Speaker
  @Environment(\.dynamicTypeSize) private var type
  @State private var day: PracticeDay?
  @State private var loadedSignature: [String] = []
  @State private var selected: PracticeActivity?
  @State private var drafts = [String: PracticeDraft]()
  @State private var repeatID: String?
  @State private var repeatDraft = PracticeDraft()
  @AppStorage("dailyPracticeActivity", store: Preferences.current) private var lastActivity = ""
  @AppStorage("dailyPracticeDay", store: Preferences.current) private var activityDay = ""
  private var signature: [String] {
    [s.today, s.dailySource, s.data.plan.interest, s.data.plan.goal, String(s.data.plan.daily), String(s.data.plan.reviewCap), s.data.mac?.id.uuidString ?? ""]
  }
  var body: some View {
    GeometryReader { area in
      content(PracticeLayout(size: area.size, type: type))
    }
  }

  private func content(_ layout: PracticeLayout) -> some View {
    VStack(spacing: 0) {
      PageHeader(tr("Practice", "练习"), "") {
        NavigationLink {
          FreePractice()
        } label: {
          HStack(spacing: 6) {
            if type < .xLarge { Image(systemName: "slider.horizontal.3").font(.footnote) }
            if type.isAccessibilitySize {
              Image(systemName: "slider.horizontal.3")
            } else {
              Text(tr("Free practice", "自由练习")).font(.subheadline.weight(.medium))
            }
          }.padding(.horizontal, 12).headerPill()
        }.buttonStyle(.plain).fixedSize().accessibilityLabel(tr("Free practice", "自由练习"))
          .accessibilityIdentifier("practice-free")
      }.dynamicTypeSize(...(layout.compact ? DynamicTypeSize.xLarge : .xxLarge))
        .padding(.horizontal, layout.inset).padding(.top, 8).padding(.bottom, layout.compact ? 8 : 12)
      if let day {
        let current = selected ?? day.next ?? .choice
        PracticeTabs(layout: layout, plan: day, current: current) { kind in
          audio.stop()
          repeatID = nil
          selected = kind
          activityDay = s.today
          lastActivity = kind.rawValue
        }
        if let id = repeatID ?? day.pending(current), let m = s.index[id] {
          let q = PracticePrompt(item: m, activity: current)
          let isReplay = repeatID != nil
          let response =
            isReplay
            ? $repeatDraft
            : Binding(get: { drafts[q.id] ?? PracticeDraft() }, set: { drafts[q.id] = $0 })
          DailyQuestion(
            layout: layout, question: q, draft: response, repeating: isReplay,
            lastSpoken: current == .speak && !isReplay
              ? day.lastSpoken.flatMap { s.index[$0] } : nil,
            again: repeatSpoken,
            finish: { mark in
              if isReplay {
                repeatID = nil
                repeatDraft = PracticeDraft()
              } else if let mark {
                submit(q, mark)
              }
            }
          ).id((isReplay ? "repeat/" : "") + q.id)
        } else {
          complete(day, current)
        }
      } else {
        ProgressView().frame(maxHeight: .infinity)
      }
    }.canvas().toolbar(.hidden, for: .navigationBar)
      .onChange(of: signature, initial: true) { _, key in
        guard loadedSignature != key else { return }
        var plan = PracticeDay(s)
        // A plan adjustment may replace unanswered work, but it must not
        // replace the sentence someone was typing when they opened their Agent.
        if loadedSignature.first == key.first, let old = day {
          for kind in PracticeActivity.allCases {
            guard let id = old.pending(kind), let item = s.index[id],
              let draft = drafts[Memory.key(id, kind.mode)],
              draft.revealed || !draft.input.isEmpty || draft.usedHint || draft.didPlay,
              !kind.usesSentence || item.gap != nil
            else { continue }
            var ids = plan.tasks[kind] ?? []
            ids.removeAll { $0 == id }
            ids.insert(id, at: 0)
            plan.tasks[kind] = Array(ids.prefix(kind.capacity))
          }
        } else {
          drafts.removeAll()
        }
        loadedSignature = key
        day = plan
        if activityDay == s.today, let previous = PracticeActivity(rawValue: lastActivity),
          plan.pending(previous) != nil
        {
          selected = previous
        } else {
          selected = plan.next
        }
        repeatID = nil
      }
      .onDisappear { audio.stop() }
  }
  private func complete(_ plan: PracticeDay, _ kind: PracticeActivity) -> some View {
    ScrollView {
      VStack(spacing: 18) {
        InkMark(size: 68, mood: "happy")
        let empty = plan.tasks[kind]?.isEmpty != false
        Text(empty ? tr("No tasks here today", "今天没有这类练习") : tr("All done", "练完了"))
          .font(InkUI.read(34))
        if kind == .speak, let id = plan.lastSpoken, let m = s.index[id] {
          SpokenActions(item: m, again: repeatSpoken)
        }
        if let next = plan.next {
          Button(tr("Continue with ", "继续练习") + next.label) {
            selected = next
            activityDay = s.today
            lastActivity = next.rawValue
          }
          .buttonStyle(Primary())
        } else {
          NavigationLink {
            FreePractice()
          } label: {
            Text(tr("Free practice", "自由练习"))
          }.buttonStyle(Primary())
        }
      }.padding(.horizontal, 20).padding(.top, 64)
    }
  }
  private func repeatSpoken(_ m: Material) {
    audio.stop()
    repeatDraft = PracticeDraft()
    repeatID = m.id
  }
  private func submit(_ q: PracticePrompt, _ mark: Int) {
    guard var plan = day, plan.pending(q.activity) == q.item.id,
      let draft = drafts[q.id], s.gradePractice(q, draft: draft, rating: mark)
    else { return }
    audio.stop()
    plan.finish(q)
    day = plan
    drafts.removeValue(forKey: q.id)
    let kind =
      plan.pending(q.activity) != nil || q.activity == .speak ? q.activity : plan.next ?? q.activity
    selected = kind
    activityDay = s.today
    lastActivity = kind.rawValue
  }
}

private struct SpokenActions: View {
  @EnvironmentObject private var s: Store
  let item: Material
  let again: (Material) -> Void
  var body: some View {
    VStack(spacing: 9) {
      Text(tr("Last expression · ", "上次练习 · ") + item.title)
        .font(.subheadline).foregroundStyle(.secondary)
      HStack(spacing: 8) {
        Button(tr("Practice again", "再练一次")) { again(item) }
          .buttonStyle(Primary(light: true)).accessibilityIdentifier("speak-again")
        Button(tr("Use in Live Chat", "放进对话练")) { s.openLive(item) }
          .buttonStyle(Primary(light: true)).accessibilityIdentifier("practice-live")
      }
    }
  }
}

private struct DailyQuestion: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject private var s: Store
  @EnvironmentObject private var audio: Speaker
  @Environment(\.dynamicTypeSize) private var type
  let layout: PracticeLayout
  let question: PracticePrompt
  @Binding var draft: PracticeDraft
  let repeating: Bool
  let lastSpoken: Material?
  let again: (Material) -> Void
  let finish: (Int?) -> Void
  @State private var note = false
  @State private var ask = false
  @FocusState private var focused: Bool
  private var m: Material { question.item }
  private var kind: PracticeActivity { question.activity }
  private var source: String {
    [tr("Practice", "练习"), kind.label, m.topic].compactMap { $0 }.joined(separator: " · ")
  }
  private var needsInput: Bool { kind == .gap || kind == .dictation }
  private func reveal(_ text: String) {
    guard !draft.revealed else { return }
    audio.stop()
    focused = false
    var answer = draft
    answer.input = text
    answer.revealed = true
    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .smooth(duration: 0.30)) { draft = answer }
  }
  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if repeating {
            Text(
              tr("Practice again · Your rating and review date won’t change.", "本次重练不改变评分和复习日期。")
            )
            .font(.subheadline).foregroundStyle(.secondary)
          }
          if draft.revealed {
            VStack(alignment: .leading, spacing: 12) { feedback }
              .transition(.studyReveal(reduceMotion: reduceMotion))
          } else {
            VStack(alignment: .leading, spacing: layout.compact ? 9 : 14) { prompt }
              .transition(.studyReveal(reduceMotion: reduceMotion))
          }
          if let lastSpoken {
            SpokenActions(item: lastSpoken, again: again)
          }
        }.padding(.horizontal, layout.inset).padding(.top, layout.compact ? 8 : 12)
          .padding(.bottom, 16).id("daily-question")
      }
      .clipped()
      .scrollDismissesKeyboard(.interactively)
      .onChange(of: draft.revealed) { _, _ in proxy.scrollTo("daily-question", anchor: .top) }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if draft.revealed {
          if repeating {
            Button(tr("Done", "完成")) { finish(nil) }.buttonStyle(Primary())
              .padding(.horizontal, 20).padding(.bottom, 8).accessibilityIdentifier("repeat-done")
          } else {
            marks.padding(.horizontal, 20).padding(.vertical, 10).background(Color.paper)
          }
        }
      }
    }
    .onAppear {
      if kind == .choice && draft.choices.isEmpty {
        draft.choices = question.choices(from: s.catalog)
      }
      if kind == .dictation && !draft.revealed && !draft.didPlay && draft.input.isEmpty
        && s.activeTab == .practice
      {
        draft.didPlay = true
        audio.play(m.title)
      }
    }
    .sheet(isPresented: $note) { Note(item: m) }
    .fullScreenCover(isPresented: $ask) { Ask(item: m) }
  }
  @ViewBuilder private var prompt: some View {
    if kind == .dictation {
      VStack(spacing: 16) {
        Cassette(title: kind.label, playing: audio.playing && !audio.paused)
          .frame(maxWidth: 218).rotationEffect(.degrees(-7))
        Button {
          audio.play(m.title)
        } label: {
          HStack(spacing: 12) {
            Image(systemName: "speaker.wave.2.fill")
            Text(tr("Play again", "再听一遍")).font(.subheadline.weight(.medium))
          }.padding(.horizontal, 20).frame(minHeight: 46).background(Color.sheet, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("daily-play")
      }.padding(.vertical, 32).padding(.horizontal, 32).frame(maxWidth: .infinity)
        .background(InkPaper(color: InkUI.purple, radius: WordField.radius))
      Text(kind.heading).font(.headline).frame(maxWidth: .infinity)
    } else {
      VStack(spacing: layout.compact ? 6 : 18) {
        if kind == .speak { InkMark(size: 52, mood: "look") }
        Text(kind.heading).font(.subheadline.weight(.medium)).foregroundStyle(
          Color.ink.opacity(0.72))
        StudyText(
          question.question, source: source, size: min(layout.promptSize, question.question.count > 95 ? 24 : 29),
          centered: true
        )
        .accessibilityIdentifier("daily-prompt")
        if kind.usesSentence && !m.clue.clean.isEmpty && m.clue.clean != "____" {
          StudyText(m.clue, source: source, size: layout.compact ? 15 : 17, centered: true)
        }
      }.padding(.horizontal, layout.compact ? 14 : 22).padding(.vertical, layout.compact ? 12 : 26)
        .frame(maxWidth: .infinity, minHeight: layout.compact ? 0 : 204)
        .background(
          InkPaper(
            color: kind == .speak ? InkUI.green : kind == .gap ? WordField.wash : InkUI.yellow,
            radius: WordField.radius))
    }
    if kind == .choice {
      VStack(spacing: layout.compact ? 6 : 9) {
        ForEach(Array(draft.choices.enumerated()), id: \.offset) { n, choice in
          Button {
            reveal(choice)
          } label: {
            HStack(spacing: 14) {
              Text(["A", "B", "C", "D"][n]).font(.subheadline.weight(.medium))
                .frame(width: 30, height: 30).background(WordField.wash, in: Circle()).foregroundStyle(Color.sea)
              Text(choice).font(.system(layout.compact ? .body : .title3, design: .rounded, weight: .medium))
                .multilineTextAlignment(.leading)
              Spacer(minLength: 0)
            }.padding(.horizontal, 13).padding(.vertical, layout.compact ? 6 : 9).frame(
              maxWidth: .infinity, minHeight: layout.compact ? 44 : 55
            )
            .background(Color.sheet, in: RoundedRectangle(cornerRadius: 19))
            .overlay(
              RoundedRectangle(cornerRadius: 19).strokeBorder(
                Color.ink.opacity(0.065), lineWidth: 0.8))
          }.buttonStyle(.plain).accessibilityIdentifier("daily-choice-\(n)")
        }
      }
    }
    if needsInput {
      TextField(tr("Your answer", "输入答案"), text: $draft.input)
        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done)
        .font(.title3).padding(.horizontal, 18).frame(minHeight: 60)
        .background(Color.sheet, in: RoundedRectangle(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(Color.ink.opacity(0.1)))
        .focused($focused).accessibilityIdentifier("daily-input")
        .onSubmit { if !draft.input.clean.isEmpty { reveal(draft.input) } }
      Button(draft.input.clean.isEmpty ? tr("Show answer", "查看答案") : tr("Check answer", "核对答案")) {
        reveal(draft.input)
      }.buttonStyle(Primary()).accessibilityIdentifier("daily-check")
    }
    if kind == .speak {
      VStack(spacing: 10) {
        Text(tr("Recall the English and say a sentence aloud.", "回想英文，用它大声说一句话。"))
          .font(.headline).multilineTextAlignment(.center)
        Text(tr("Check your own answer. No recording.", "说完再自己核对，这里不会录音。"))
          .font(.subheadline).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity)
      if m.title.count > 1 {
        if draft.usedHint {
          Text(String(m.title.prefix(1)) + "…").font(.system(.title, design:.rounded, weight:.semibold))
            .foregroundStyle(Color.sea).frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityIdentifier("speak-letter")
        } else {
          Button {
            draft.usedHint = true
          } label: {
            Text(tr("Show first letter", "看首字母"))
              .font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
          }.accessibilityIdentifier("speak-hint")
        }
      }
      Button(
        m.firstExample.clean.isEmpty
          ? tr("Show word", "查看单词") : tr("Show word and example", "查看单词和例句")
      ) {
        reveal("")
      }.buttonStyle(Primary()).accessibilityIdentifier("speak-reveal")
    }
  }
  private func sound(_ text: String, label: String) -> some View {
    Button {
      audio.play(text)
    } label: {
      Image(systemName: "speaker.wave.2").frame(width: 44, height: 44).background(
        Color.sheet.opacity(0.85), in: Circle())
    }.buttonStyle(.plain).accessibilityLabel(label)
  }
  @ViewBuilder private var feedback: some View {
    let correct = draft.input.answerKey == m.title.answerKey
    VStack(spacing: 10) {
      if kind != .speak {
        let caption =
          correct
          ? tr("Correct", "回答正确")
          : draft.input.clean.isEmpty
            ? tr("Answer", "答案") : tr("Your answer · ", "你的回答 · ") + draft.input
        Label(caption, systemImage: correct ? "checkmark.circle" : "book")
          .font(.subheadline.weight(.medium)).foregroundStyle(Color.ink.opacity(0.72))
          .accessibilityIdentifier("daily-result")
      }
      HStack(spacing: 10) {
        StudyText(m.title, source: source, size: m.title.count < 13 ? 40 : 29, centered: true)
        sound(m.title, label: tr("Listen to word", "朗读单词"))
      }
      StudyText(m.definition, source: source, size: 17, centered: true)
    }.padding(22).frame(maxWidth: .infinity)
      .background(InkPaper(color: kind == .speak || correct ? InkUI.green : WordField.wash, radius: WordField.radius))
    if !question.sentence.clean.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text(tr("Example", "例句")).font(.subheadline.weight(.semibold))
        EntryLine(sentence: question.sentence, word: m.title,
          translation: WordNotes.translation(for: question.sentence, item: m))
      }.environment(\.studyAccent, WordAnswer.target)
        .studyPaper()
    }
    if kind.usesSentence {
      VStack(spacing: 10) {
        Button {
          draft.wordOpen.toggle()
        } label: {
          HStack {
            Text(tr("Word familiarity", "单词熟悉程度")).font(.subheadline.weight(.medium))
            Spacer(minLength: 4)
            Text(draft.wordRating.map(ratingName) ?? tr("Optional", "选填"))
              .font(.footnote).foregroundStyle(.secondary)
            Image(systemName: draft.wordOpen ? "chevron.up" : "chevron.down").font(.footnote)
          }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("word-rating")
        if draft.wordOpen {
          let card = TaskCard(item: m, mode: .meaning)
          if let memory = s.data.memory[card.id] {
            Text(tr("Current rating · ", "已记录 · ") + ratingName(memory.rating))
              .font(.footnote).foregroundStyle(.secondary)
          }
          ratingRow(card, optional: true)
          Text(tr("Saved with your sentence rating. Tap again to clear.", "随整句评分一起保存，再点一次可取消。"))
            .font(.footnote).foregroundStyle(.secondary)
        }
      }.padding(.horizontal, 14).padding(.vertical, draft.wordOpen ? 12 : 3)
        .background(Color.sheet, in: RoundedRectangle(cornerRadius: 18))
    }
    HStack {
      Star(item: m)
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
    }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
    if let noteText = s.data.notes[m.id] { Text(noteText).font(.subheadline).panel(.butter) }
  }
  private var marks: some View {
    VStack(spacing: 10) {
      Text(
        kind == .speak
          ? tr("Could you say it in a sentence?", "你能用它说出一句话吗？")
          : kind == .dictation
            ? tr("Could you spell it?", "你能拼出来吗？") : tr("Rate the whole sentence", "评价整句的熟悉程度")
      )
      .font(.subheadline.weight(.medium))
      ratingRow(TaskCard(item: m, mode: kind.mode), optional: false)
    }
  }
  private func ratingRow(_ card: TaskCard, optional: Bool) -> some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
    return layout {
      ForEach(1...3, id: \.self) { r in
        let selected = optional && draft.wordRating == r
        let due = s.project(card, r).due
        Button {
          if optional { draft.wordRating = selected ? nil : r } else { finish(r) }
        } label: {
          VStack(spacing: 4) {
            Text(ratingName(r)).font(.subheadline.weight(.semibold)).minimumScaleFactor(0.76)
              .lineLimit(1)
            Text(Day.distance(s.today, due) == 1 ? tr("Tomorrow", "明天") : String(due.suffix(5))).font(.caption.monospacedDigit())
          }.frame(maxWidth: .infinity, minHeight: optional ? 54 : 60)
            .background(
              (optional && !selected)
                ? Color.paper : WordAnswer.grades[r - 1], in: RoundedRectangle(cornerRadius: 13, style:.continuous)
            )
            .overlay(RoundedRectangle(cornerRadius:13,style:.continuous).strokeBorder(Color.sea.opacity(selected ? 0.65 : 0), lineWidth: 1.5))
        }.buttonStyle(.plain)
          .accessibilityIdentifier((optional ? "word-rate-" : "daily-rate-") + String(r))
          .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }
}

private struct FreePractice: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject var s: Store
  @State var group = "focus"
  var daily: String { s.dailySource }
  @State var topic = ""
  @State var shuffle = true
  @State private var history = false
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
  @Environment(\.locale) var locale
  @Environment(\.dynamicTypeSize) var type
  var body: some View {
    let list = words
    let due = s.due
    let new = s.schedule.cards
    let reading = s.dayMaterial(.reading)
    let listening = s.dayMaterial(.listening)
    ScrollViewReader { proxy in
      LearningScroll {
        HStack(spacing: 14) {
          Button {
            dismiss()
          } label: {
            Image(systemName: "chevron.left").iconButton()
          }.buttonStyle(.plain).accessibilityLabel(tr("Today’s practice", "今日练习"))
            .accessibilityIdentifier("practice-back")
          Text(tr("Free practice", "自由练习")).font(.title3.weight(.semibold)).minimumScaleFactor(0.8)
          Spacer(minLength: 0)
          InkAgentButton()
        }
      } content: {
        VStack(alignment: .leading, spacing: 14) {
          Button {
            s.openShelf()
          } label: {
            HStack {
              Label(tr("Library", "资料库"), systemImage: "books.vertical")
              Spacer()
              Image(systemName: "chevron.right").font(.footnote)
            }.padding(.horizontal, 17).frame(minHeight: 48)
              .background(Color.sheet, in: Capsule())
          }.buttonStyle(.plain).accessibilityIdentifier("practice-shelf")
          quickPractice(reading, listening)
          Divider()
          if !s.todayWords.isEmpty {
            Button(tr("Practise today’s words", "练习今日所学")) {
              group = "today"
              proxy.scrollTo("custom-practice", anchor: .top)
            }.buttonStyle(Primary())
              .accessibilityIdentifier("practice-today")
          }
          SectionTitle(tr("Choose your material", "选择练习范围")).id("custom-practice")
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
                ForEach(Set(s.catalog.compactMap(\.topic)).sorted(), id: \.self) {
                  Text($0).tag($0)
                }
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

          Divider()
          VStack(alignment: .leading, spacing: 14) {
            HStack {
              NavigationLink {
                CourseHub(seed: "")
              } label: {
                HStack(spacing: 9) {
                  Image(systemName: "calendar")
                  Text(tr("Study plan", "学习计划")).font(.subheadline.weight(.medium))
                  Image(systemName: "chevron.right").font(.caption.weight(.medium))
                }.padding(.horizontal, 14).frame(minHeight: 38)
                  .background(Color.sheet, in: Capsule())
                  .overlay(Capsule().strokeBorder(Color.ink.opacity(0.09), lineWidth: 0.8))
                  .shadow(color: .black.opacity(0.04), radius: 4, y: 2)
              }.buttonStyle(.plain).accessibilityIdentifier("practice-plan")
              Spacer()
              Text(tr("Today", "今天")).font(.subheadline).foregroundStyle(.secondary)
            }.padding(.bottom, 4)
            lessonCover(reading ?? listening)
          }
          Divider()
          HStack {
            SectionTitle(Kind.word.label)
            Picker(
              tr("Daily list", "每日词库"), selection: Binding(get: { daily }, set: { s.setSource($0) })
            ) {
              ForEach(s.listKeys, id: \.self) { key in Text(s.listName(key)).tag(key) }
            }.pickerStyle(.menu).accessibilityIdentifier("daily-list")
              .font(.subheadline.weight(.medium)).lineLimit(1)
          }
          Text(s.loadSummary).font(.footnote).foregroundStyle(Color.sea)
          let layout =
            type.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
          layout {
            Button {
              s.startRound(new)
            } label: {
              stat(
                "square.stack.3d.up", tr("New words", "学习新词"),
                tr("\(s.learned) of \(s.quota) today", "今日 \(s.learned) / \(s.quota) 词"),
                .apricot)
            }.accessibilityIdentifier("practice-new").disabled(new.isEmpty)
            Button {
              s.startRound(due)
            } label: {
              stat(
                "arrow.counterclockwise", tr("Review", "复习"),
                tr("\(due.count) due", "待复习 \(due.count) 题"), .lilac)
            }.accessibilityIdentifier("practice-review").disabled(due.isEmpty)
          }.buttonStyle(.plain)
          if new.isEmpty && s.newSlots > 0 {
            Text(tr("No new words here. Choose another list.", "此词库已没有新词，请切换词库。")).font(.footnote)
          }
          HStack {
            NavigationLink {
              DictionaryView()
            } label: {
              Label(tr("Dictionary", "词典"), systemImage: "text.book.closed").frame(minHeight: 44)
            }
            Spacer()
            Button {
              history = true
            } label: {
              Label(tr("History", "历史记录"), systemImage: "clock.arrow.circlepath").frame(
                minHeight: 44)
            }
          }.font(.subheadline.weight(.medium))
          NavigationLink {
            speakingPlan
          } label: {
            Label(tr("Plan speaking practice", "规划口语练习"), systemImage: "mic")
              .font(.subheadline.weight(.medium)).frame(minHeight: 44)
          }
          FocusDetail()
          TutorBar(
            request: tr("I want to learn vocabulary about ", "我想学这些领域的词："),
            label: tr("Change my focus", "调整学习重点"))
          LessonQueue()
          DisclosureGroup(tr("More ways to practise","更多练习")) {
            VStack(alignment: .leading, spacing: 14) {
              TodayContent()
          CourseLink()
          if !s.interests.isEmpty && s.dailySource.isEmpty, let m = s.todayCards.first?.item,
            !s.matches(m, s.interests)
          {
            Button {
              s.openTutor(tr("Create words for my interests.", "按兴趣为我创建新词。"))
            } label: {
              Line(
                icon: "text.badge.plus", title: tr("Create words for your interests", "按兴趣生成新词"),
                detail: tr("Your other lists are still available.", "其他词库仍可使用。")
              ).panel()
            }.buttonStyle(.plain)
          }
          HStack {
            SectionTitle(tr("Your lessons", "今日课程"))
            Button {
              s.openAgent()
            } label: {
              Label(tr("Create", "定制"), systemImage: "plus").font(.subheadline.bold()).fixedSize()
                .frame(minHeight: 44)
            }
          }
          TopicLessons()
          if let item = listening { StoryRow(m: item) }
              NavigationLink { PhotoCredits() } label: {
                Label(tr("Photo sources","照片来源"), systemImage:"camera").frame(minHeight:44)
              }
            }
          }.accessibilityIdentifier("word-more")
        }.padding(.horizontal, 20).padding(.bottom, 30)
      }.canvas().toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $history) { History() }
    }
  }
  private func stat(_ icon: String, _ title: String, _ detail: String, _ color: Color) -> some View
  {
    VStack(alignment: .leading, spacing: 3) {
      Image(systemName: icon).font(.title3.weight(.medium)).padding(.bottom, 8)
      Text(title).font(.headline)
      Text(detail).font(.subheadline)
    }.foregroundStyle(Color.ink).padding(.horizontal, 16).padding(.vertical, 13)
      .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
      .background(color, in: RoundedRectangle(cornerRadius: 18))
  }
  @ViewBuilder private func lessonCover(_ sample: Material?) -> some View {
    if let course = s.course, let lesson = course.current {
      let n = course.sessions.firstIndex { $0.id == lesson.id }.map { $0 + 1 } ?? lesson.position
      let terms =
        lesson.packet?.terms.count ?? lesson.recipe?.count
        ?? course.recipe(s.today, s.due.count).count
      let ready = lesson.day == s.today && lesson.packet != nil
      let duration = lesson.recipe?.minutes ?? course.plan.minutes
      NavigationLink {
        if ready { LessonPage(id: lesson.id) } else { CourseHub(seed: "") }
      } label: {
        PracticeCover(
          title: lesson.packet?.title ?? lesson.action,
          caption: course.plan.level + "   ·   "
            + tr(
              "\(duration) min   ·   Lesson \(n) of \(course.sessions.count)",
              "\(duration) 分钟   ·   第 \(n)/\(course.sessions.count) 课"),
          date: Day.date(lesson.day) ?? Date(),
          photo: PhotoPlate(lesson: lesson, plan: course.plan),
          details: [
            ("book", tr("\(terms) words", "\(terms) 个词")), ("headphones", tr("1 listen", "1 段听力")),
            ("mic", tr("1 reply", "1 次回答")),
          ],
          action: ready
            ? (lesson.step > 0 ? tr("Continue lesson", "继续课程") : tr("Start lesson", "开始课程"))
            : tr("Open lesson", "打开课程"))
      }.buttonStyle(.plain).accessibilityIdentifier("practice-lesson")
    } else if let material = sample {
      let count = material.body.split(whereSeparator: \.isWhitespace).count
      let qs = material.quiz?.count ?? 0
      let activity = material.kind == .reading ? tr("Read", "阅读") : tr("Listen", "听力")
      NavigationLink {
        Reader(item: material)
      } label: {
        PracticeCover(
          title: material.title,
          caption: [
            material.topic == "F1" ? "Formula 1" : material.topic, activity,
            material.readingDuration,
          ].compactMap { $0 }.joined(separator: "   ·   "),
          date: Date(), photo: PhotoPlate(item: material),
          details: [
            ("book", tr("\(count) words", "\(count) 词")), ("headphones", tr("1 listen", "1 段听力")),
          ]
            + (qs > 0
              ? [
                ("text.badge.checkmark", tr(qs == 1 ? "1 question" : "\(qs) questions", "\(qs) 道题"))
              ] : []),
          action: tr("Start lesson", "开始课程"))
      }.buttonStyle(.plain).accessibilityIdentifier("practice-lesson")
    }
  }
  private var speakingIcon: some View {
    PracticeTool(icon: .speaking, text: tr("Speaking", "口语"))
  }
  private var speakingPlan: some View {
    CourseHub(seed: tr("I want to practise speaking about ", "我想练习如何用英语谈论") + s.data.plan.interest)
  }
  private var speakingCue: Material? {
    func playable(_ m: Material) -> Bool {
      guard let cue = m.opener, !cue.clean.isEmpty else { return false }
      return !(m.reply ?? m.firstExample).clean.isEmpty
    }
    let recent = s.schedule.cards.map(\.item) + s.todayWords
    if let match = recent.first(where: playable) { return match }
    let topics = s.interests
    let candidates = s.catalog.filter(playable)
    let matching = candidates.filter { s.matches($0, topics, topicOnly: true) }
    let pool = matching.isEmpty ? candidates : matching
    return pool.min { a, b in
      let ad = s.data.memory[Memory.key(a.id, .dialogue)]?.due ?? ""
      let bd = s.data.memory[Memory.key(b.id, .dialogue)]?.due ?? ""
      return ad < bd
    }
  }
  private func quickPractice(_ reading: Material?, _ listening: Material?) -> some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 28))
    return layout {
      if let reading {
        NavigationLink {
          Reader(item: reading)
        } label: {
          PracticeTool(icon: .reading, text: Kind.reading.label)
        }.accessibilityIdentifier("skill-reading").accessibilityHint(reading.title)
      }
      if let listening {
        NavigationLink {
          Reader(item: listening)
        } label: {
          PracticeTool(icon: .listening, text: Kind.listening.label)
        }.accessibilityIdentifier("skill-listening").accessibilityHint(listening.title)
      }
      Group {
        if let drill = s.learner.drills.first {
          NavigationLink {
            DrillView(id: drill.id)
          } label: {
            speakingIcon
          }
        } else if let cue = speakingCue {
          Button {
            s.startRound([TaskCard(item: cue, mode: .dialogue)])
          } label: {
            speakingIcon
          }
        } else {
          NavigationLink {
            speakingPlan
          } label: {
            speakingIcon
          }
        }
      }.accessibilityIdentifier("skill-speaking")
    }.buttonStyle(.plain)
  }
}

private struct PracticeTool: View {
  enum Tool { case reading, listening, speaking }
  let icon: Tool
  let text: String
  var body: some View {
    VStack(spacing: 8) {
      Canvas { context, _ in
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let stroke =
          [Tool.reading: 0x855632, .listening: 0x674d8a, .speaking: 0x365c7b][icon] ?? 0x242321
        func draw(_ path: Path, fill: Int? = nil, outline: Int? = nil) {
          if let fill { context.fill(path, with: .color(.adaptive(fill, fill))) }
          let color = outline ?? stroke
          context.stroke(
            path, with: .color(.adaptive(color, color)),
            style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        func lines(_ pairs: [(CGFloat, CGFloat)]) -> Path {
          var path = Path()
          path.addLines(pairs.map { point($0.0, $0.1) })
          return path
        }
        switch icon {
        case .reading:
          draw(Path(CGRect(x: 3, y: 7, width: 34, height: 24)), fill: 0xe3a745)
          var path = Path()
          path.move(to: point(4, 5))
          path.addQuadCurve(to: point(21, 9), control: point(15, 3))
          path.addQuadCurve(to: point(38, 5), control: point(30, 3))
          path.addLine(to: point(38, 29))
          path.addQuadCurve(to: point(21, 33), control: point(29, 28))
          path.addQuadCurve(to: point(4, 29), control: point(14, 28))
          path.closeSubpath()
          draw(path, fill: 0xfff0b9)
          draw(lines([(21, 9), (21, 32)]))
          for y: CGFloat in [12, 17, 22] { draw(lines([(8, y), (y == 22 ? 14 : 17, y + 2)])) }
          draw(lines([(27, 6), (27, 18), (30, 15), (33, 17), (33, 5), (27, 6)]), fill: 0xec895d)
        case .listening:
          var path = Path()
          path.move(to: point(4, 23))
          path.addCurve(to: point(38, 23), control1: point(1, -5), control2: point(41, -5))
          path.addLine(to: point(35, 23))
          path.addCurve(to: point(7, 23), control1: point(37, 0), control2: point(5, 0))
          path.closeSubpath()
          draw(path, fill: 0xc3a9ec)
          for x: CGFloat in [4, 28] {
            draw(
              Path(roundedRect: CGRect(x: x, y: 17, width: 10, height: 17), cornerRadius: 5),
              fill: 0xc3a9ec)
            draw(lines([(x + 3, 20), (x + 3, 29)]), outline: 0xfffcf8)
          }
        case .speaking:
          draw(
            Path(roundedRect: CGRect(x: 13, y: 2, width: 16, height: 22), cornerRadius: 8),
            fill: 0xb3d7f3)
          var path = Path()
          path.move(to: point(8, 16))
          path.addCurve(to: point(34, 16), control1: point(8, 34), control2: point(34, 34))
          draw(path)
          draw(lines([(21, 29), (21, 35)]))
          draw(lines([(14, 35), (28, 35)]))
          for y: CGFloat in [10, 15] {
            for x: CGFloat in [14, 24] { draw(lines([(x, y), (x + 4, y)])) }
          }
        }
      }.frame(width: 42, height: 39)
        .rotationEffect(.degrees(icon == .reading ? -9 : icon == .listening ? 8 : 11))
        .accessibilityHidden(true)
      Text(text).font(.subheadline.weight(.medium)).tracking(-0.2).minimumScaleFactor(0.73)
    }.foregroundStyle(Color.ink).frame(maxWidth: .infinity).contentShape(Rectangle())
  }
}

private struct TicketDate: View {
  let value: String
  @Environment(\.dynamicTypeSize) private var type
  // Each digit encodes a row of a 3 × 7 dot-matrix stamp.
  private static let glyphs: [Character: String] = [
    "0": "7555557", "1": "2622227", "2": "7117447", "3": "7117117", "4": "5557111", "5": "7447117",
    "6": "7447557", "7": "7111222", "8": "7557557", "9": "7557117", "A": "2557555", "B": "6556556",
    "C": "3444443", "D": "6555556", "E": "7446447", "F": "7446444", "G": "3445553", "J": "1111152",
    "L": "4444447", "M": "5775555", "N": "5777755", "O": "2555552", "P": "6556444", "R": "6556655",
    "S": "3446116", "T": "7222222", "U": "5555557", "V": "5555552", "Y": "5552222", " ": "0000000",
  ]
  var body: some View {
    if !type.isAccessibilitySize && value.allSatisfy({ Self.glyphs[$0] != nil }) {
      Canvas { context, _ in
        for (i, char) in value.enumerated() {
          for (j, bits) in (Self.glyphs[char] ?? "").enumerated() {
            for k in 0..<3 where ((bits.wholeNumberValue ?? 0) & (4 >> k)) != 0 {
              let x = CGFloat(i) * 9.24 + CGFloat(k) * 2.1
              let y = CGFloat(j) * 2.1
              context.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: 1.65, height: 1.65)),
                with: .color(Color.ink.opacity(0.75)))
            }
          }
        }
      }.frame(width: CGFloat(value.count) * 9.24, height: 15)
        .accessibilityElement().accessibilityLabel(value)
    } else {
      Text(value).font(.system(.subheadline, design: .monospaced, weight: .medium)).tracking(1)
    }
  }
}

private struct PracticeCover: View {
  let title: String, caption: String
  let date: Date
  let photo: PhotoPlate
  let details: [(String, String)]
  let action: String
  @Environment(\.dynamicTypeSize) var type
  @Environment(\.locale) var locale

  var body: some View {
    VStack(spacing: 22) {
      VStack(alignment: .leading, spacing: 0) {
        Color.adaptive(0xc6e4f9, 0x436a86).frame(height: 13)
        HStack {
          TicketDate(
            value: date.formatted(.dateTime.month(.abbreviated).day().locale(locale)).uppercased())
          Spacer()
          Image(systemName: "flag.checkered").font(.system(size: 28, weight: .medium))
            .rotationEffect(.degrees(11)).accessibilityHidden(true)
        }.padding(.horizontal, 18).frame(minHeight: 46)
        photo.frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 8)).padding(
          .horizontal, 13)
        VStack(alignment: .leading, spacing: 5) {
          Text(title).font(InkUI.read(33)).tracking(-1).lineLimit(
            type.isAccessibilitySize ? nil : 2
          )
          .fixedSize(horizontal: false, vertical: true)
          Text(caption).font(.footnote).foregroundStyle(.secondary)
        }.padding(.horizontal, 17).padding(.vertical, 13)
        perforation
        let layout =
          type.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
          : AnyLayout(HStackLayout(spacing: 0))
        layout {
          ForEach(details.indices, id: \.self) { i in
            HStack(spacing: 7) {
              Image(systemName: details[i].0)
              Text(details[i].1).minimumScaleFactor(0.72)
            }.frame(maxWidth: .infinity)
            if !type.isAccessibilitySize && i + 1 < details.count { Divider().frame(height: 15) }
          }
        }.font(.footnote.weight(.medium)).foregroundStyle(Color.ink.opacity(0.84)).padding(
          .horizontal, 10
        )
        .frame(minHeight: 54).padding(.vertical, type.isAccessibilitySize ? 16 : 0)
      }.background(InkPaper(color: .adaptive(0xfefdf5, 0x24313a), radius: 19))
        .clipShape(RoundedRectangle(cornerRadius: 19))
        .shadow(color: .black.opacity(0.07), radius: 6, y: 4)
        .shadow(color: .black.opacity(0.08), radius: 0.8, y: 1)
        .rotationEffect(.degrees(type.isAccessibilitySize ? 0 : -1.2))
        .padding(.horizontal, 7)
      HStack(spacing: 10) {
        Text(action)
        Image(systemName: "arrow.right")
      }.font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 52)
        .background(InkUI.green, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.ink.opacity(0.08), lineWidth: 0.8))
    }.foregroundStyle(Color.ink).multilineTextAlignment(.leading)
  }
  private var perforation: some View {
    Canvas { context, size in
      var line = Path()
      line.move(to: CGPoint(x: 0, y: 0.5))
      line.addLine(to: CGPoint(x: size.width, y: 0.5))
      context.stroke(
        line, with: .color(Color.ink.opacity(0.22)),
        style: StrokeStyle(lineWidth: 1.25, dash: [3, 2]))

    }.frame(height: 1)
      .overlay {
        HStack {
          Circle().fill(Color.paper).frame(width: 18, height: 18).offset(x: -9)
          Spacer()
          Circle().fill(Color.paper).frame(width: 18, height: 18).offset(x: 9)
        }
      }.allowsHitTesting(false)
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
        ProgressView(
          value: Double(min(offset + 1, round.cards.count)),
          total: Double(max(1, round.cards.count))
        ).padding(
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
    }
    .modifier(CardLookahead(cards: round.cards.dropFirst(offset), active: !previous))
    .onDisappear { audio.stop() }.sheet(isPresented: $previous) {
      NavigationStack {
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            ForEach(submitted.reversed()) { a in
              VStack(alignment: .leading, spacing: 12) {
                Text(a.mode.name).font(.caption.bold()).foregroundStyle(Color.sea)
                StudyText(a.question ?? a.title, source: a.mode.name, size: 22)
                if let r = a.response, !r.isEmpty { Text(tr("Your answer: ", "你的回答为 ") + r) }
                StudyText(a.answer ?? a.title, source: a.mode.name, size: 20)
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
  @Environment(\.dynamicTypeSize) private var type
  @ViewBuilder private var studyCard: some View {
    // Avoid any picture, transcript or phonetic hint before committing a guess.
    if shown {
      if !input.isEmpty {
        Label(
          wrong ? tr("Your answer: ", "你的答案为 ") + input : tr("Correct", "回答正确"),
          systemImage: wrong ? "xmark.circle" : "checkmark.circle"
        ).foregroundStyle(wrong ? .orange : .green)
      }
      VStack(spacing: 13) {
        Image(systemName: "flag.checkered").font(.title2).rotationEffect(.degrees(10))
          .accessibilityHidden(true)
        Button {
          audio.play(m.title)
        } label: {
          HStack(spacing: 9) {
            Text(m.title).font(InkUI.read(m.title.count < 14 ? 52 : 31)).tracking(-1)
            Image(systemName: "speaker.wave.2").font(.body)
          }.frame(minHeight: 44)
        }.buttonStyle(.plain)
        Definition(m: m)
        if prompt != m.title {
          Button {
            audio.play(card.mode == .dialogue ? prompt : m.title)
          } label: {
            Label(prompt, systemImage: "speaker.wave.2").font(.subheadline)
          }.frame(minHeight: 44)
        }
      }.foregroundStyle(Color.ink).multilineTextAlignment(.center)
        .padding(.horizontal, 30).padding(.vertical, 34)
        .frame(maxWidth: .infinity, minHeight: 262)
        .background {
          InkPaper(color: InkUI.yellow, radius: 0).overlay {
            Canvas { context, size in
              for y in stride(from: CGFloat(56), to: size.height - 24, by: 34) {
                context.fill(
                  Path(CGRect(x: 24, y: y, width: size.width - 48, height: 1)),
                  with: .color(Color.ink.opacity(0.08)))
              }
            }
          }
        }.clipShape(StudyPaperShape())
      if let ex = card.mode == .dialogue ? (m.reply ?? m.example) : m.example {
        HStack(alignment: .top, spacing: 8) {
          StudyText(ex, source: m.title, size: 22, centered: true, highlight: m.title)
          Button {
            audio.play(ex)
          } label: {
            Image(systemName: "speaker.wave.2").font(.subheadline)
              .frame(width: 44, height: 44).contentShape(Circle())
          }.buttonStyle(.plain).accessibilityLabel(tr("Listen to example", "朗读例句"))
        }
      }
      if let tip = m.tip {
        DisclosureGroup(tr("Usage", "用法提示")) { Text(tip).font(.footnote) }
      }
      if wrong {
        Text(
          tr("Recorded as Unknown. Review on ", "已按忘记记录，复习日期为 ")
            + (s.data.memory[card.id]?.due ?? "")
        )
        .font(.footnote)
      }
    } else if card.mode == .meaning {
      InkWordCard(item: m) { audio.play(m.title) }
      InkExample(item: m).padding(.vertical, 8)
    } else if [.listen, .dictation].contains(card.mode) {
      VStack(spacing: 14) {
        Cassette(title: card.mode.name, playing: audio.playing)
          .frame(maxWidth: 236).rotationEffect(.degrees(-7))
        Button {
          audio.play(m.title)
        } label: {
          Image(systemName: "speaker.wave.2").frame(width: 50, height: 50)
            .background(Color.sheet, in: Circle())
        }.accessibilityLabel(tr("Listen", "朗读"))
      }.padding(.horizontal, 34).padding(.vertical, 32)
        .frame(maxWidth: .infinity).background(InkPaper(color: InkUI.purple, radius: 0))
        .clipShape(StudyPaperShape())
      Text(prompt).font(InkUI.read(25)).multilineTextAlignment(.center)
    } else {
      VStack(spacing: 14) {
        if card.mode == .dialogue { InkMark(size: 72, mood: "look") }
        let size: CGFloat = prompt.count < 15 ? 46 : prompt.count < 36 ? 32 : 25
        if card.mode == .choice {
          Text(prompt).font(InkUI.read(size))
            .tracking(-0.6).multilineTextAlignment(.center).lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
        } else {
          StudyText(prompt, source: card.mode.name, size: size, centered: true)
        }
        if ![Mode.gap, .recall].contains(card.mode) {
          Button {
            audio.play(card.mode == .dialogue ? prompt : m.title)
          } label: {
            Image(systemName: "speaker.wave.2").frame(width: 44, height: 44)
              .background(Color.sheet.opacity(0.7), in: Circle())
          }.accessibilityLabel(tr("Listen", "朗读"))
        }
      }.padding(.horizontal, 28).padding(.vertical, 34)
        .frame(maxWidth: .infinity, minHeight: card.mode == .choice ? 190 : 282)
        .background(InkPaper(color: card.mode == .dialogue ? InkUI.green : InkUI.yellow, radius: 0))
        .clipShape(StudyPaperShape())
    }
  }
  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        HStack {
          Text(card.mode.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.sea)
          Spacer(minLength: 10)
          if shown || card.mode == .meaning, let topic = m.topic {
            Text(topic).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
          }
        }
        studyCard
        if !shown {
          if [.gap, .dictation].contains(card.mode) {
            TextField(tr("Your answer", "输入答案"), text: $input).focused($focused)
              .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.done)
              .onSubmit { if !input.clean.isEmpty { submit(input) } }.panel()
          }
          if card.mode == .choice {
            ForEach(Array(choices.enumerated()), id: \.offset) { idx, option in
              Button {
                submit(option)
              } label: {
                HStack(spacing: 12) {
                  Text(["A", "B", "C"][idx]).font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34).foregroundStyle(Color.sea).background(
                      Color.mist, in: Circle()
                    )
                    .accessibilityHidden(true)
                  Text(option).multilineTextAlignment(.leading)
                }.panel()
              }.buttonStyle(.plain)
            }
          }
          if card.mode == .dialogue {
            Text(tr("Say your reply aloud before checking.", "先开口回答，再看示范。")).foregroundStyle(
              .secondary)
          }
        } else {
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
              Label("Ask", systemImage: "bubble.left")
            }
          }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }
      }.padding(20)
    }.scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom) {
        Group {
          if shown {
            if wrong {
              Button(tr("Next", "下一题")) { advance(1) }.buttonStyle(Primary())
            } else {
              VStack(spacing: 10) {
                Text(tr("How well did you know it?", "你对它有多熟悉？")).font(.subheadline)
                  .foregroundStyle(.secondary)
                let layout =
                  type.isAccessibilitySize
                  ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                  ForEach(1...3, id: \.self) { r in
                    let due = s.project(card, r).due
                    Button {
                      advance(r)
                    } label: {
                      VStack(spacing: 4) {
                        Text(ratingName(r)).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                        Text(String(due.suffix(5))).font(.caption.monospacedDigit())
                      }.frame(maxWidth: .infinity, minHeight: 62).foregroundStyle(
                        Color.ink
                      ).background(
                        r == 3 ? InkUI.green : r == 1 ? .sheet : InkUI.purple,
                        in: Capsule())
                    }.accessibilityIdentifier("rate-\(r)")
                  }
                }
              }
            }
          } else if [.gap, .dictation].contains(card.mode) {
            Button(input.clean.isEmpty ? tr("I don’t know", "不会") : tr("Check answer", "检查答案")) {
              submit(input)
            }.buttonStyle(Primary())
          } else if card.mode != .choice {
            HStack(spacing: 12) {
              Button {
                submit(nil)
              } label: {
                HStack(spacing: 10) {
                  Text(
                    card.mode == .meaning ? tr("Show meaning", "查看释义") : tr("Show answer", "查看答案"))
                  Image(systemName: "arrow.right")
                }
              }.buttonStyle(Primary()).accessibilityIdentifier("reveal")
              if card.mode == .meaning && !m.firstExample.clean.isEmpty {
                Button {
                  audio.play(m.firstExample)
                } label: {
                  Image(systemName: "waveform").frame(width: 52, height: 52)
                    .background(Color.sheet, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel(tr("Listen to example", "朗读例句"))
              }
            }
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
      .fullScreenCover(isPresented: $questionContext) { Ask(item: m) }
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
