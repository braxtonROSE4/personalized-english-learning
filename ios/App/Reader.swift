import NaturalLanguage
import SwiftUI

struct Lookup: Identifiable {
  let id = UUID()
  let word: String
  var sentence: String = ""
}
struct Reader: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  let item: Material
  @State var open = false
  @State var selected: Lookup?
  @State var ask = false
  @AppStorage("rate", store: Preferences.current) var rate = 1.0
  var m: Material { s.index[item.id] ?? item }
  var lines: [String] {
    let tokenizer = NLTokenizer(unit: .sentence)
    let text = m.body
    tokenizer.string = text
    return tokenizer.tokens(for: text.startIndex..<text.endIndex).map { String(text[$0]).clean }
      .filter { !$0.isEmpty }
  }
  func linked(_ text: String) -> AttributedString {
    var result = AttributedString(text)
    guard let regex = try? NSRegularExpression(pattern: "[A-Za-z]+(?:['’-][A-Za-z]+)*") else {
      return result
    }
    for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
      if let r = Range(match.range, in: text), let range = Range(r, in: result) {
        result[range].link = URL(string: "studyword://local/" + String(text[r]))
      }
    }
    return result
  }
  var body: some View {
    let script = lines
    let show = open || m.kind == .reading
    ScrollView {
      VStack(alignment: .leading, spacing: 17) {
        Text((m.topic ?? m.kind.label).uppercased()).font(.caption.bold()).tracking(1.2)
          .foregroundStyle(Color.sea)
        Text(m.title).font(.book(.largeTitle))
        ItemTools(item: m)
        if m.kind == .listening {
          Button {
            open.toggle()
          } label: {
            Label(
              open ? tr("Hide transcript", "隐藏原文") : tr("Show transcript", "显示原文"),
              systemImage: open ? "eye.slash" : "eye")
          }.buttonStyle(Primary(light: true))
        }
        if show {
          Text(tr("Tap a word for its definition.", "点按单词查看释义。")).font(.caption).foregroundStyle(
            .secondary)
          ForEach(Array(script.enumerated()), id: \.offset) { i, line in
            Text(linked(line)).contextMenu {
              Button(tr("Listen to sentence", "朗读此句")) {
                audio.play(script, from: i, speed: Float(rate), once: true)
              }
              Button(tr("Save or ask about this sentence", "收藏这句或提问")) {
                audio.stop()
                selected = Lookup(word: "", sentence: line)
              }
            }.tint(.ink).font(.system(.title3, design: .serif)).lineSpacing(7)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(audio.playing && i == audio.position ? Color.butter : .clear)
              .environment(
                \.openURL,
                OpenURLAction { url in
                  if url.scheme == "studyword" {
                    audio.stop()
                    selected = Lookup(word: url.lastPathComponent, sentence: line)
                    return .handled
                  }
                  return .discarded
                })
          }
          if let h = m.hint {
            DisclosureGroup(tr("Chinese help", "中文提示")) { Text(h).padding(.top, 8) }.panel()
          }
          if let words = m.words {
            ScrollView(.horizontal, showsIndicators: false) {
              HStack {
                ForEach(words, id: \.self) { w in
                  Button(w) { selected = Lookup(word: w) }.buttonStyle(.bordered)
                }
              }
            }
          }
        } else {
          Image(systemName: "waveform").font(.system(size: 50)).foregroundStyle(Color.sea).frame(
            maxWidth: .infinity
          ).padding(.top, 16)
          Text(
            tr(
              "Listen once before reading. Choose a sentence to hear it again.",
              "先听一遍，再看原文。点击序号重听句子。")
          ).foregroundStyle(.secondary)
        }
        ScrollView(.horizontal, showsIndicators: true) {
          HStack {
            ForEach(script.indices, id: \.self) { i in
              Button {
                audio.play(script, from: i, speed: Float(rate), once: true)
              } label: {
                Text(String(i + 1)).frame(width: 44, height: 44).background(
                  i == audio.position ? Color.foam : Color.sheet, in: Circle())
              }
            }
          }
        }
        if !s.data.completed.contains(m.id) {
          Button(m.kind == .reading ? tr("Mark as read", "标记已读") : tr("Mark as listened", "标记已听")) {
            s.edit { $0.completed.insert(m.id) }
          }.buttonStyle(Primary(light: true))
        } else {
          Label(tr("Completed", "已完成"), systemImage: "checkmark.circle.fill").foregroundStyle(
            Color.sea)
        }
        Questions(m: m)
        if let p = m.prompt { Text(p).font(.book(.headline)).panel(.butter) }
        References(sources: m.sources ?? [])
      }.padding(20)
    }.canvas().navigationTitle(m.kind.label).navigationBarTitleDisplayMode(.inline)
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 3) {
          HStack {
            Text(tr("Sentence", "句子")).font(.caption.weight(.medium))
            Text("\(min(script.count,audio.position+1)) / \(script.count)").font(
              .caption.monospacedDigit()
            ).accessibilityIdentifier("position")
            ProgressView(
              value: Double(min(script.count, audio.position + 1)),
              total: Double(max(1, script.count)))
          }.padding(.horizontal, 22)
          HStack(spacing: 4) {
            Spacer(minLength: 0)
            Button {
              if audio.playing {
                if audio.paused && audio.rate != Float(rate) {
                  audio.play(script, from: audio.position, speed: Float(rate), once: audio.single)
                } else {
                  audio.toggle()
                }
              } else {
                audio.play(script, from: 0, speed: Float(rate))
              }
            } label: {
              Image(systemName: audio.playing && !audio.paused ? "pause.fill" : "play.fill").frame(
                width: 48, height: 48
              ).foregroundStyle(Color.navy).background(Color.leaf, in: Circle())
            }.accessibilityLabel(tr("Play or pause", "播放或暂停")).accessibilityIdentifier("play")
              .accessibilityValue(
                audio.paused
                  ? tr("Paused", "已暂停")
                  : audio.playing ? tr("Playing", "播放中") : tr("Stopped", "已停止"))
            Spacer(minLength: 0)
            Button {
              audio.play(script, from: max(0, audio.position - 1), speed: Float(rate))
            } label: {
              Image(systemName: "backward.end.fill").frame(width: 44, height: 44)
            }.accessibilityLabel(tr("Previous sentence", "上一句"))
            Spacer(minLength: 0)
            Button {
              audio.play(
                script, from: min(script.count - 1, audio.position + 1), speed: Float(rate))
            } label: {
              Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
            }.accessibilityLabel(tr("Next sentence", "下一句"))
            Spacer(minLength: 0)
            Button {
              audio.stop()
              audio.position = 0
            } label: {
              Image(systemName: "stop.fill").frame(width: 44, height: 44)
            }.accessibilityLabel(tr("Stop", "停止")).accessibilityIdentifier("stop")
            Spacer(minLength: 0)
            Menu {
              ForEach([0.65, 0.8, 1, 1.15, 1.3], id: \.self) { v in
                Button(String(v) + "×") {
                  rate = v
                  if audio.playing && !audio.paused {
                    audio.play(script, from: audio.position, speed: Float(v), once: audio.single)
                  }
                }
              }
            } label: {
              Text(String(rate) + "×").bold().frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityIdentifier("speed")
            Spacer(minLength: 0)
          }.padding(.horizontal, 12)
        }.padding(.vertical, 8).background(.regularMaterial)
      }.toolbar(.hidden, for: .tabBar).onAppear { audio.position = 0 }.onDisappear { audio.stop() }
      .onChange(of: m) { _, _ in
        audio.stop()
        audio.position = 0
      }
      .sheet(item: $selected) { lookup in
        NavigationStack {
          DictionaryView(query: lookup.word, sentence: lookup.sentence, encounter: lookup.word)
            .toolbar { Close() }
        }
      }
  }
}
struct Questions: View {
  @EnvironmentObject var s: Store
  let m: Material
  var body: some View {
    let answers = s.data.answers[m.id] ?? []
    let qs = m.quiz ?? []
    if !qs.isEmpty {
      SectionTitle(tr("Check your understanding", "理解练习"))
      if answers.count == qs.count {
        let correct = zip(answers, qs).filter { $0 == $1.answer }.count
        Text(tr("\(correct) of \(qs.count) correct", "答对 \(correct) 题，共 \(qs.count) 题")).font(
          .headline)
      }
      ForEach(qs.indices, id: \.self) { i in
        if i <= answers.count {
          let q = qs[i]
          VStack(alignment: .leading, spacing: 10) {
            Text("\(i+1). " + q.question).font(.headline)
            if i < answers.count {
              let a = answers[i]
              Label(
                q.choices[a], systemImage: a == q.answer ? "checkmark.circle.fill" : "xmark.circle"
              ).foregroundStyle(a == q.answer ? .green : .orange)
              if a != q.answer { Text(q.choices[q.answer]).bold() }
              Text(q.reason).font(.subheadline)
            } else {
              ForEach(q.choices.indices, id: \.self) { j in
                Button {
                  guard (s.data.answers[m.id] ?? []).count == i else { return }
                  s.edit {
                    $0.answers[m.id, default: []].append(j)
                    if $0.exerciseDays == nil { $0.exerciseDays = [:] }
                    $0.exerciseDays?[s.today, default: 0] += 1
                  }
                } label: {
                  Text(q.choices[j]).multilineTextAlignment(.leading).panel(.foam)
                }.accessibilityIdentifier("quiz-\(i)-\(j)")
              }
            }
          }.panel()
        }
      }
    }
  }
}
