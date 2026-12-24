import NaturalLanguage
import SwiftUI

struct Lookup: Identifiable {
  let id = UUID()
  let word: String
  var sentence: String = ""
}
private enum ReaderJump: Hashable {
  case start
  case paragraph(Int)
  case question(Int)
  case summary
}

struct Reader: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  let item: Material
  @State var open = false
  @State private var asking = false
  @State private var noting = false
  @State var selected: Lookup?
  @State private var readingPosition = 0
  @State private var restored = false
  @State private var deferCover = false
  @State private var visible = false
  @State private var jump: ReaderJump?
  private var answered: Int { s.data.answers[m.id]?.count ?? 0 }
  private var questionCount: Int { m.quiz?.count ?? 0 }
  @AppStorage("rate", store: Preferences.current) var rate = 1.0
  var m: Material { s.index[item.id] ?? item }
  private struct Paragraph: Identifiable {
    let id: Int
    var target: ReaderJump { .paragraph(id) }
    let sentences: [String]
  }
  private var paragraphs: [Paragraph] {
    let tokenizer = NLTokenizer(unit: .sentence)
    var offset = 0
    return m.body.components(separatedBy: .newlines).compactMap { raw in
      let text = raw.clean
      guard !text.isEmpty else { return nil }
      tokenizer.string = text
      var sentences = tokenizer.tokens(for: text.startIndex..<text.endIndex)
        .map { String(text[$0]).clean }.filter { !$0.isEmpty }
      if sentences.isEmpty { sentences = [text] }
      defer { offset += sentences.count }
      return Paragraph(id: offset, sentences: sentences)
    }
  }
  @State private var dictation = false
  @State private var enlarged = false
  @AppStorage(PhotoAgent.refresh, store: Preferences.current) private var photoVersion = 0
  @State private var photo: PhotoCredit?
  private var listening: Bool { m.kind == .listening }
  private var topic: String {
    if let value = m.topic?.clean, !value.isEmpty { return value }
    return m.kind.label
  }
  private var masthead: some View {
    VStack(alignment: .leading, spacing: 0) {
      ZStack {
        if listening && photo == nil {
          InkPaper(color: InkUI.purple, radius: 29)
          Cassette(title: topic, playing: audio.playing && !audio.paused)
            .frame(width: 222).rotationEffect(.degrees(-7))
        }
        PhotoPlate(item: m, caption: $photo)
          .frame(height: 202).opacity(photo == nil ? 0 : 1)
      }.frame(height: listening || (photo != nil && !deferCover) ? 202 : 0)
        .clipShape(RoundedRectangle(cornerRadius: 29))
      Text(
        [topic == "F1" ? "Formula 1" : topic, m.readingDuration]
          .joined(separator: "   ·   ")
      )
      .font(.subheadline).foregroundStyle(Color.sea).padding(.top, 18)
      Text(m.title).font(InkUI.read(37)).tracking(-1.1)
        .fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.ink)
        .padding(.top, 9)
      Text(s.readingStatus(m)).font(.subheadline.weight(.medium)).foregroundStyle(Color.sea)
        .padding(.top, 8).accessibilityIdentifier("reader-status")
    }
  }

  @ViewBuilder private var attribution: some View {
    if !deferCover, let photo, let url = URL(string: photo.source) {
      HStack(spacing: 8) {
        Link(destination: url) {
          Text(
            [photo.title, photo.date, "© " + photo.author, photo.license].filter {
              !$0.isEmpty
            }.joined(separator: " · ")
          ).font(.caption).multilineTextAlignment(.leading)
            .foregroundStyle(Color.ink.opacity(0.7)).frame(minHeight: 44)
        }
        if photo.id.hasPrefix("commons-") {
          Menu {
            Button(tr("Don’t show this photo again", "不再显示这张照片")) {
              Task {
                await PhotoAgent.shared.hide(photo.id)
                photoVersion += 1
              }
            }.accessibilityIdentifier("hide-this-photo")
          } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44)
          }.accessibilityIdentifier("photo-actions").accessibilityLabel(tr("Photo options", "照片选项"))
        }
      }
    }
  }
  var body: some View {
    let blocks = paragraphs
    let script = blocks.flatMap(\.sentences)
    ScrollViewReader { proxy in
      ScrollView {
        content(script, blocks: blocks)
      }.coordinateSpace(name: "reading-page")
        .task(id: jump) {
          guard let target = jump else { return }
          if case .paragraph = target { await Task.yield() }
          guard !Task.isCancelled else { return }
          proxy.scrollTo(target, anchor: .top)
          jump = nil
        }
    }.canvas().navigationTitle(m.kind.label).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          if !listening && audio.playing {
            Button(action: ask) {
              InkMark(size: 25).frame(width: 40, height: 44)
            }.accessibilityLabel("Ask").accessibilityIdentifier("reader-audio-ask")
          }
          Star(item: m).foregroundStyle(Color.ink)
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) { controls(script) }
      .fullScreenCover(isPresented: $asking) { Ask(item: m) }
      .sheet(isPresented: $noting) { Note(item: m) }
      .toolbar(.hidden, for: .tabBar)
      .onAppear {
        visible = true
        if !restored {
          restore(script, blocks: blocks)
          restored = true
        } else {
          restoreAudio()
        }
      }
      .onDisappear {
        visible = false
        audio.stop()
        // Bookmarks do not mutate the archive. Refresh shelf and daily labels on return.
        s.objectWillChange.send()
      }
      .onChange(of: m) { _, _ in restore(script, blocks: blocks) }
      .onChange(of: audio.position) { _, n in
        guard visible, selected == nil, !asking, audio.lines == script, script.indices.contains(n),
          n != readingPosition
        else { return }
        remember(n, blocks: blocks)
      }
      .sheet(item: $selected, onDismiss: restoreAudio) { lookup in
        NavigationStack {
          DictionaryView(
            query: lookup.word, sentence: lookup.sentence, encounter: lookup.word, origin: m.title
          )
          .toolbar { Close() }
        }.presentationDetents([.large])
      }
      .sheet(isPresented: $dictation) {
        SentenceDictation(item: m, lines: script, start: readingPosition, rate: Float(rate))
      }
  }

  private func ask() {
    audio.stop()
    asking = true
  }

  private func rewind() {
    readingPosition = 0
    s.rememberReading(m, sentence: 0, paragraph: 0)
    restoreAudio()
    if !listening { jump = .start }
  }

  private func restoreAudio() {
    audio.stop()
    audio.position = readingPosition
    audio.cursor.words = 0
  }

  private func restore(_ script: [String], blocks: [Paragraph]) {
    let n = s.readingBookmark(m)?.sentence ?? 0
    remember(script.indices.contains(n) ? n : 0, blocks: blocks)
    restoreAudio()
    if !listening, let block = blocks.last(where: { $0.id <= readingPosition }), block.id > 0 {
      // An asynchronously loaded cover above this paragraph would move the text.
      deferCover = photo == nil
      jump = block.target
    }
  }

  private func remember(_ sentence: Int, blocks: [Paragraph]) {
    guard let paragraph = blocks.lastIndex(where: { $0.id <= sentence }) else { return }
    readingPosition = sentence
    s.rememberReading(m, sentence: sentence, paragraph: paragraph)
  }

  private func content(_ script: [String], blocks: [Paragraph]) -> some View {
    VStack(alignment: .leading, spacing: 15) {
      masthead.id(ReaderJump.start)
        .onGeometryChange(for: Bool.self) { proxy in
          proxy.frame(in: .named("reading-page")).minY >= 0
        } action: { atTop in
          if atTop && jump == nil { deferCover = false }
        }
      if listening {
        ReaderControls(script: script, rate: $rate, compact: false, rewind: rewind)
          .padding(.horizontal, 18).padding(.vertical, 14)
          .background(InkPaper(color: InkUI.purple, radius: 28))
        Button {
          open.toggle()
        } label: {
          HStack(spacing: 12) {
            Image(systemName: "doc.plaintext")
            Text(open ? tr("Hide transcript", "隐藏原文") : tr("Show transcript", "显示原文"))
              .font(.body.weight(.medium)).foregroundStyle(Color.ink)
            Spacer()
            Image(systemName: open ? "chevron.up" : "chevron.down")
          }.padding(.horizontal, 18).frame(minHeight: 50)
            .background(Color.sheet, in: Capsule())
        }.accessibilityLabel(
          open ? tr("Hide transcript", "隐藏原文") : tr("Show transcript", "显示原文"))
      }
      if open || !listening {
        transcript(script, blocks: blocks)
      } else {
        Text(
          tr(
            "Listen once before reading. Choose a sentence to hear it again.",
            "先听一遍，再看原文。点击序号重听句子。")
        )
        .font(.subheadline).foregroundStyle(.secondary)
      }
      if !script.isEmpty {
        if listening {
          Button {
            audio.stop()
            dictation = true
          } label: {
            HStack {
              Text(tr("Try dictation", "逐句听写"))
              Spacer()
              Image(systemName: "arrow.right")
            }
          }.buttonStyle(Primary()).accessibilityIdentifier("dictation-start")
        }
        sentenceIndex(script)
      }
      HStack {
        Button {
          noting = true
        } label: {
          Label(tr("Note", "笔记"), systemImage: "square.and.pencil")
        }
        Spacer()
        let wordCount = m.body.split(whereSeparator: \.isWhitespace).count
        Text(tr("\(wordCount) words", "\(wordCount) 词")).font(.footnote).foregroundStyle(
          .secondary)
      }.frame(minHeight: 44)
      attribution
      if !s.data.completed.contains(m.id) {
        Button(listening ? tr("Mark as listened", "标记已听") : tr("Mark as read", "标记已读")) {
          s.markReading(m)
        }.buttonStyle(Primary(light: true)).accessibilityIdentifier("reader-mark")
      } else {
        Label(
          listening ? tr("Marked as listened", "已标记为已听") : tr("Marked as read", "已标记为已读"),
          systemImage: "checkmark.circle.fill"
        ).foregroundStyle(Color.sea).accessibilityIdentifier("reader-marked")
      }
      Questions(m: m)
      if s.finishedReading(m) {
        Button(tr("Done", "完成")) { dismiss() }
          .buttonStyle(Primary()).accessibilityIdentifier("reader-exit")
      }
      if let p = m.prompt { Text(p).font(.book(.headline)).panel(.butter) }
      References(sources: m.sources ?? [])
      NavigationLink {
        PhotoCredits()
      } label: {
        Label(tr("Photo sources", "照片来源"), systemImage: "photo")
          .font(.subheadline).frame(minHeight: 44)
      }.accessibilityIdentifier("reader-photo-sources")
    }.padding(.horizontal, 20).padding(.vertical, 12)
  }

  @ViewBuilder private func controls(_ script: [String]) -> some View {
    if !listening && audio.playing {
      ReaderControls(script: script, rate: $rate, compact: true, rewind: rewind)
        .padding(.horizontal, 18).padding(.vertical, 8).background(.regularMaterial)
    } else {
      HStack(spacing: 10) {
        if !listening {
          Button {
            enlarged.toggle()
          } label: {
            Text("Aa").font(.body.weight(.medium)).frame(minWidth: 60, minHeight: 52)
              .background(Color.sheet, in: Capsule())
          }.accessibilityLabel(
            enlarged ? tr("Smaller text", "缩小字号") : tr("Larger text", "增大字号"))
          Button {
            audio.play(script, from: readingPosition, speed: Float(rate))
          } label: {
            Image(systemName: "play.fill").frame(width: 52, height: 52).background(
              Color.sheet, in: Circle())
          }.disabled(script.isEmpty).accessibilityIdentifier("play")
            .accessibilityLabel(tr("Read aloud", "朗读文章"))
        }
        if questionCount > 0 {
          Button {
            audio.stop()
            jump = answered < questionCount ? .question(answered) : .summary
          } label: {
            Text(
              answered < questionCount
                ? tr("Quiz \(answered)/\(questionCount)", "答题 \(answered)/\(questionCount)")
                : tr("Results", "查看结果")
            )
            .font(.subheadline.weight(.semibold)).monospacedDigit()
            .multilineTextAlignment(.center).padding(.horizontal, 10)
            .frame(minWidth: 48, maxWidth: .infinity, minHeight: 52)
            .background(Color.sheet, in: Capsule())
          }.accessibilityIdentifier("reader-quiz")
            .accessibilityHint(
              answered < questionCount
                ? tr("Go to question \(answered + 1)", "前往第 \(answered + 1) 题")
                : tr("Review your score", "查看答题结果"))
        }
        Button(action: ask) {
          HStack(spacing: 6) {
            InkMark(size: 26)
            Text(
              listening || questionCount > 0
                ? "Ask"
                : tr("Ask about this passage", "询问这篇文章")
            )
            .font(.body.weight(.medium)).minimumScaleFactor(0.83).multilineTextAlignment(
              .center)
          }.padding(.horizontal, 10).padding(.vertical, 6).frame(
            maxWidth: .infinity, minHeight: 52
          )
          .background(InkUI.green, in: Capsule())
        }.accessibilityLabel("Ask")
      }.buttonStyle(.plain).foregroundStyle(Color.ink).padding(.horizontal, 20)
        .padding(.vertical, 8).background(Color.paper)
    }
  }
  private func sentenceIndex(_ script: [String]) -> some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(spacing: 8) {
          ForEach(script.indices, id: \.self) { i in
            Button {
              audio.play(script, from: i, speed: Float(rate), once: true)
            } label: {
              Text(String(i + 1)).font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(i == audio.position ? Color.mist : Color.sheet, in: Circle())
            }.id(i).accessibilityIdentifier("sentence-\(i)")
              .accessibilityLabel(tr("Play sentence \(i+1)", "朗读第 \(i+1) 句"))
          }
        }
      }.onChange(of: audio.position, initial: true) { _, n in
        proxy.scrollTo(n, anchor: .center)
      }
    }.frame(minHeight: 44)
  }
  private func linkedPassage(_ block: Paragraph, script: [String]) -> some View {
    let value = block.sentences.joined(separator: " ")
    var start = 0
    let ranges = block.sentences.map { line in
      defer { start += line.utf16.count + 1 }
      return NSRange(location: start, length: line.utf16.count)
    }
    func index(_ offset: Int) -> Int {
      block.id + (ranges.firstIndex(where: { NSLocationInRange(offset, $0) }) ?? 0)
    }
    func find(_ term: String, _ offset: Int) {
      let i = index(offset)
      guard script.indices.contains(i) else { return }
      audio.stop()
      selected = Lookup(
        word: term, sentence: (term.isEmpty || script[i].contains(term)) ? script[i] : value)
    }
    var line = SelectableStudyLine(
      value: value, size: enlarged ? 25 : listening ? 20 : 21,
      centered: false, highlight: "", pick: find)
    line.extraActions = { offset in
      [
        UIAction(
          title: tr("Listen to sentence", "朗读此句"), image: UIImage(systemName: "speaker.wave.2")
        ) { _ in
          audio.play(script, from: index(offset), speed: Float(rate), once: true)
        },
        UIAction(
          title: tr("Save or ask about this sentence", "收藏这句或提问"),
          image: UIImage(systemName: "bookmark")
        ) { _ in
          find("", offset)
        },
      ]
    }
    let playing = audio.playing ? audio.position - block.id : -1
    let words = m.words ?? []
    line.decorate = { text in
      let style = NSMutableParagraphStyle()
      style.lineSpacing = enlarged ? 9 : 6
      let all = NSRange(location: 0, length: text.length)
      text.addAttributes([.paragraphStyle: style, .kern: -0.23], range: all)
      if ranges.indices.contains(playing) {
        text.addAttribute(.backgroundColor, value: UIColor(Color.mist), range: ranges[playing])
      }
      for word in words where !word.clean.isEmpty {
        let escaped = NSRegularExpression.escapedPattern(for: word)
        guard
          let regex = try? NSRegularExpression(pattern: "(?i)(?<![a-z])" + escaped + "(?![a-z])")
        else { continue }
        for match in regex.matches(in: value, range: all) {
          text.addAttributes(
            [
              .foregroundColor: UIColor(Color.sea),
              .backgroundColor: UIColor(Color.adaptive(0xdfedfa, 0x274761)),
              .underlineStyle: NSUnderlineStyle.single.union(.patternDash).rawValue,
            ], range: match.range)
        }
      }
    }
    return line.fixedSize(horizontal: false, vertical: true).frame(
      maxWidth: .infinity, alignment: .leading)
  }
  @ViewBuilder private func transcript(_ script: [String], blocks: [Paragraph]) -> some View {
    if listening {
      LazyVStack(alignment: .leading, spacing: 9) {
        ForEach(Array(script.enumerated()), id: \.offset) { i, line in
          let active = audio.playing && i == audio.position
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button {
              audio.play(script, from: i, speed: Float(rate), once: true)
            } label: {
              Image(systemName: active && !audio.paused ? "waveform" : "play.fill")
                .font(.footnote).frame(width: 40, height: 44)
                .background(Color.sheet, in: Circle())
            }.accessibilityLabel(tr("Listen to sentence", "朗读此句"))
              .accessibilityIdentifier("transcript-\(i)")
            linkedPassage(Paragraph(id: i, sentences: [line]), script: script)
          }.padding(.vertical, 6).padding(.horizontal, 8)
            .background(active ? Color.mist : .clear, in: RoundedRectangle(cornerRadius: 12))
        }
      }
    } else {
      LazyVStack(alignment: .leading, spacing: 17) {
        ForEach(blocks, id: \.target) { block in
          linkedPassage(block, script: script)
            .accessibilityIdentifier("reader-paragraph-\(block.id)")
            .onGeometryChange(for: Bool.self) { proxy in
              let frame = proxy.frame(in: .named("reading-page"))
              return frame.minY <= 64 && frame.maxY > 64
            } action: { atTop in
              guard atTop, visible, !audio.playing, !asking, selected == nil, jump == nil,
                !(block.id..<(block.id + block.sentences.count)).contains(readingPosition)
              else { return }
              remember(block.id, blocks: blocks)
              audio.position = block.id
              audio.cursor.words = 0
            }
            .id(block.target)
        }
      }
    }
    Text(tr("Tap a word for its definition.", "点按单词查看释义。")).font(.caption).foregroundStyle(
      .secondary)
    if let h = m.hint {
      DisclosureGroup(tr("Chinese help", "中文提示")) { Text(h).padding(.top, 8) }.panel()
    }
    if let words = m.words {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          ForEach(words, id: \.self) { w in
            Button(w) {
              audio.stop()
              selected = Lookup(word: w)
            }.buttonStyle(.bordered)
          }
        }
      }
    }
  }
}

// Synthesis has no stable timestamps. Show the shape of the script by word
// length, advancing with actual speech callbacks instead of guessing a duration.
private struct SpeechMeter: View {
  @ObservedObject var cursor: SpeechCursor
  let script: [String]
  let position: Int
  var body: some View {
    let groups = script.map { $0.split(whereSeparator: \.isWhitespace) }
    let words = groups.flatMap { $0 }
    let played = groups.prefix(position).reduce(0) { $0 + $1.count } + cursor.words
    let n = min(72, words.count)
    Canvas { context, size in
      guard n > 0 else { return }
      let width = size.width / CGFloat(n)
      for i in 0..<n {
        let start = i * words.count / n
        let stop = (i + 1) * words.count / n
        let average = words[start..<stop].reduce(0) { $0 + $1.count } / max(1, stop - start)
        let height = CGFloat(min(45, 5 + 4 * average))
        let bar = CGRect(
          x: CGFloat(i) * width, y: (size.height - height) / 2, width: max(2, min(width * 0.61, 6)),
          height: height)
        context.fill(
          Path(roundedRect: bar, cornerRadius: 3),
          with: .color(start < played ? Color.sea : Color.sea.opacity(0.32)))
      }
    }.frame(height: 46).accessibilityHidden(true)
  }
}

private struct ReaderControls: View {
  @EnvironmentObject var audio: Speaker
  let script: [String]
  @Binding var rate: Double
  let compact: Bool
  let rewind: () -> Void
  var body: some View {
    VStack(spacing: compact ? 4 : 8) {
      if !compact { SpeechMeter(cursor: audio.cursor, script: script, position: audio.position) }
      HStack(spacing: 6) {
        Text(tr("Sentence", "句子")).font(.caption.weight(.medium))
        Text("\(min(script.count,audio.position+1)) / \(script.count)").font(
          .caption.monospacedDigit()
        )
        .accessibilityIdentifier("position")
        if compact {
          ProgressView(
            value: Double(min(script.count, audio.position + 1)),
            total: Double(max(1, script.count)))
        } else {
          Spacer()
          Text(tr("Speed", "语速") + "  " + String(rate) + "×").font(.caption)
        }
      }.foregroundStyle(.secondary)
      HStack(spacing: 2) {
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
          Text(String(rate) + "×").font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.7).frame(minWidth: 44, minHeight: 44)
        }.accessibilityIdentifier("speed")
        Spacer(minLength: 0)
        Button {
          audio.play(script, from: max(0, audio.position - 1), speed: Float(rate))
        } label: {
          Image(systemName: "backward.end.fill").frame(width: 44, height: 44)
        }.accessibilityLabel(tr("Previous sentence", "上一句"))
        Spacer(minLength: 0)
        Button {
          if audio.playing {
            if audio.paused && audio.rate != Float(rate) {
              audio.play(script, from: audio.position, speed: Float(rate), once: audio.single)
            } else {
              audio.toggle()
            }
          } else {
            audio.play(script, from: audio.position, speed: Float(rate))
          }
        } label: {
          Image(systemName: audio.playing && !audio.paused ? "pause.fill" : "play.fill")
            .frame(width: compact ? 46 : 60, height: compact ? 46 : 60)
            .foregroundStyle(Color.white).background(Color.navy, in: Circle())
        }.accessibilityLabel(tr("Play or pause", "播放或暂停")).accessibilityIdentifier("play")
          .accessibilityValue(
            audio.paused
              ? tr("Paused", "已暂停") : audio.playing ? tr("Playing", "播放中") : tr("Stopped", "已停止"))
        Spacer(minLength: 0)
        Button {
          audio.play(script, from: min(script.count - 1, audio.position + 1), speed: Float(rate))
        } label: {
          Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
        }.accessibilityLabel(tr("Next sentence", "下一句"))
        Spacer(minLength: 0)
        Button {
          rewind()
        } label: {
          Image(systemName: "stop.fill").frame(width: 44, height: 44)
        }.accessibilityLabel(tr("Stop", "停止")).accessibilityIdentifier("stop")
      }.disabled(script.isEmpty)
    }
  }
}

struct Cassette: View {
  let title: String
  let playing: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    GeometryReader { proxy in
      let unit = proxy.size.width / 290
      ZStack {
        RoundedRectangle(cornerRadius: 13 * unit)
          .fill(
            LinearGradient(
              colors: [
                Color.white, Color(red: 0.76, green: 0.69, blue: 0.91),
                Color(red: 0.6, green: 0.53, blue: 0.74),
              ], startPoint: .topLeading, endPoint: .bottom)
          )
          .overlay(
            RoundedRectangle(cornerRadius: 13 * unit).strokeBorder(
              .black.opacity(0.4), lineWidth: 1)
          )
          .shadow(color: .purple.opacity(0.32), radius: 1, y: 4)
        VStack(spacing: 0) {
          VStack(spacing: 0) {
            HStack {
              Text("A").font(.system(size: 14 * unit, weight: .bold))
                .foregroundStyle(.white).frame(width: 22 * unit, height: 22 * unit)
                .background(
                  Color(red: 0.26, green: 0.20, blue: 0.37), in: RoundedRectangle(cornerRadius: 4))
              Text(title).font(.editorial(28 * unit, italic: true)).lineLimit(1).minimumScaleFactor(
                0.5
              )
              .frame(maxWidth: .infinity).foregroundStyle(Color(red: 0.24, green: 0.17, blue: 0.33))
              Image(systemName: "arrow.right").foregroundStyle(.black)
            }.padding(.horizontal, 14 * unit).frame(height: 44 * unit)
            ZStack {
              VStack(spacing: 0) {
                ForEach([0xffeab2, 0xf2b450, 0xef785c, 0x9874c0, 0x584779, 0xffeab1], id: \.self) {
                  value in
                  Color.adaptive(value, value).frame(height: 8 * unit)
                }
              }
              HStack(spacing: 0) {
                spool(unit)
                Spacer()
                spool(unit)
              }.padding(.horizontal, 5 * unit).frame(width: 152 * unit, height: 42 * unit)
                .background(Color(red: 0.33, green: 0.25, blue: 0.4), in: Capsule())
                .padding(7 * unit).background(
                  Color(red: 0.74, green: 0.66, blue: 0.86), in: Capsule()
                )
                .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
            }
          }.padding(.bottom, 14 * unit)
            .background(
              Color(red: 1, green: 0.98, blue: 0.91), in: RoundedRectangle(cornerRadius: 10 * unit))
          HStack(spacing: 16 * unit) {
            ForEach(0..<4, id: \.self) { i in
              if i == 2 { Spacer() }
              RoundedRectangle(cornerRadius: (i == 0 || i == 3 ? 7 : 2) * unit).fill(
                .black.opacity(0.55)
              )
              .frame(width: 13 * unit, height: 13 * unit)
            }
          }.padding(.horizontal, 46 * unit).padding(.top, 16 * unit)
        }.padding(.horizontal, 14 * unit)
      }
    }.aspectRatio(290 / 185, contentMode: .fit)
      .shadow(color: .black.opacity(0.15), radius: 8, y: 10)
      .accessibilityHidden(true)
  }
  private func spool(_ unit: CGFloat) -> some View {
    Image(systemName: "gearshape.fill").font(.system(size: 29 * unit)).foregroundStyle(.white)
      .rotationEffect(.degrees(playing && !reduceMotion ? 360 : 0))
      .animation(
        playing && !reduceMotion ? .linear(duration: 2).repeatForever(autoreverses: false) : nil,
        value: playing
      )
      .frame(width: 40 * unit, height: 40 * unit).background(Color.black.opacity(0.6), in: Circle())
  }
}

private struct SentenceDictation: View {
  let item: Material
  let lines: [String]
  let rate: Float
  @State private var index: Int
  @State private var input = ""
  @State private var checked = false
  @FocusState private var focused: Bool
  @EnvironmentObject private var audio: Speaker
  @EnvironmentObject private var store: Store
  @Environment(\.dismiss) private var dismiss
  init(item: Material, lines: [String], start: Int, rate: Float) {
    self.item = item
    self.lines = lines
    self.rate = rate
    _index = State(initialValue: lines.indices.contains(start) ? start : 0)
  }
  func play(_ speed: Float) {
    audio.play(lines, from: index, speed: speed, once: true)
  }
  private func tokens(_ str: String) -> [String] {
    str.key.replacingOccurrences(of: "’", with: "'")
      .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" })
      .map(String.init)
  }
  private func check() {
    guard lines.indices.contains(index), !checked else { return }
    audio.stop()
    focused = false
    if !input.clean.isEmpty {
      guard
        store.edit({ archive in
          if archive.exerciseDays == nil { archive.exerciseDays = [:] }
          archive.exerciseDays?[store.today, default: 0] += 1
        })
      else { return }
    }
    checked = true
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        if lines.indices.contains(index) {
          let expected = lines[index]
          VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 16) {
              Cassette(
                title: item.topic ?? tr("Dictation", "听写"), playing: audio.playing && !audio.paused
              )
              .frame(maxWidth: 200).rotationEffect(.degrees(-7))
              HStack(spacing: 16) {
                Button {
                  play(rate)
                } label: {
                  Image(systemName: "play.fill").font(.headline).frame(width: 50, height: 50)
                    .foregroundStyle(Color.ink).background(Color.sheet, in: Circle())
                }.accessibilityLabel(tr("Play sentence", "播放此句")).accessibilityIdentifier(
                  "dictation-play")
                Text(
                  tr("Sentence \(index+1) of \(lines.count)", "第 \(index+1) 句，共 \(lines.count) 句")
                )
                .font(.subheadline.weight(.medium))
              }
            }.foregroundStyle(Color.ink).padding(.horizontal, 24).padding(.vertical, 30)
              .frame(maxWidth: .infinity)
              .background(InkPaper(color: InkUI.purple, radius: 0))
              .clipShape(StudyPaperShape())
            SectionTitle(tr("What did you hear?", "你听到了什么？"))
            if checked {
              if !input.clean.isEmpty {
                Text(input).font(.editorial(21, relativeTo: .title3)).lineSpacing(4).panel()
              }
              let same = !input.clean.isEmpty && tokens(input) == tokens(expected)
              VStack(alignment: .leading, spacing: 9) {
                Text(same ? tr("Exactly right", "完全正确") : tr("Compare with the original", "核对原句"))
                  .font(.subheadline.weight(.semibold)).foregroundStyle(Color.sea)
                Text(expected).font(.editorial(22, relativeTo: .title3)).lineSpacing(4)
                  .textSelection(.enabled)
              }.panel(same ? .mist : .butter).accessibilityIdentifier("dictation-result")
              Button(tr("Try again", "再试一次")) {
                input = ""
                checked = false
              }.frame(minHeight: 44)
            } else {
              TextField(tr("Type the sentence here…", "请输入句子…"), text: $input, axis: .vertical)
                .lineLimit(4...10).autocorrectionDisabled().textInputAutocapitalization(.never)
                .focused($focused).padding(17)
                .background(Color.sheet, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier("dictation-input")
              Button {
                play(min(0.8, rate))
              } label: {
                Label(tr("Play slowly", "慢速播放"), systemImage: "tortoise")
              }.frame(minHeight: 44)
              Text(
                tr(
                  "Replay as often as you like. Case and final punctuation don’t count.",
                  "可以反复听。大小写与句末标点不计入结果。")
              ).font(.subheadline).foregroundStyle(.secondary)
            }
          }.padding(20)
        }
      }.scrollDismissesKeyboard(.interactively).canvas()
        .navigationTitle(tr("Dictation", "听写")).navigationBarTitleDisplayMode(.inline)
        .toolbar { Close() }
        .safeAreaInset(edge: .bottom) {
          if checked {
            Button(
              index + 1 < lines.count ? tr("Next sentence", "下一句") : tr("Back to listening", "返回听力")
            ) {
              guard index + 1 < lines.count else {
                dismiss()
                return
              }
              input = ""
              checked = false
              index += 1
              play(rate)
            }.buttonStyle(Primary()).padding(.horizontal, 20).padding(.bottom, 8)
          } else {
            Button(input.clean.isEmpty ? tr("Show answer", "查看答案") : tr("Check my answer", "核对答案"))
            { check() }
            .buttonStyle(Primary()).accessibilityIdentifier("dictation-check").padding(
              .horizontal, 20
            ).padding(.bottom, 8)
          }
        }
    }.modifier(ErrorPresenter()).onDisappear { audio.stop() }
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
      ForEach(qs.indices, id: \.self) { i in
        if i <= answers.count {
          let q = qs[i]
          VStack(alignment: .leading, spacing: 10) {
            Text("\(i+1). " + q.question).font(.book(.title3))
            if i < answers.count {
              let a = answers[i]
              Label(
                q.choices[a], systemImage: a == q.answer ? "checkmark.circle.fill" : "xmark.circle"
              ).font(.subheadline.weight(.medium)).foregroundStyle(Color.ink)
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .background(
                  a == q.answer ? Color.mist : Color.apricot, in: RoundedRectangle(cornerRadius: 13)
                )
              if a != q.answer { Text(q.choices[q.answer]).bold() }
              Text(q.reason).font(.subheadline)
            } else {
              ForEach(q.choices.indices, id: \.self) { j in
                Button {
                  s.answerReading(m, question: i, choice: j)
                } label: {
                  HStack(spacing: 12) {
                    Text(["A", "B", "C"].indices.contains(j) ? ["A", "B", "C"][j] : String(j + 1))
                      .font(.subheadline.weight(.semibold))
                      .foregroundStyle(Color.sea).frame(width: 33, height: 33)
                      .background(Color.sheet, in: Circle()).accessibilityHidden(true)
                    Text(q.choices[j]).multilineTextAlignment(.leading).foregroundStyle(Color.ink)
                    Spacer(minLength: 0)
                  }.padding(12).background(Color.mist, in: RoundedRectangle(cornerRadius: 15))
                }.accessibilityIdentifier("quiz-\(i)-\(j)")
              }
            }
          }.panel().id(ReaderJump.question(i))
        }
      }
      if answers.count == qs.count {
        let correct = zip(answers, qs).filter { $0 == $1.answer }.count
        VStack(alignment: .leading, spacing: 12) {
          Label(
            tr("\(correct) of \(qs.count) correct", "答对 \(correct) 题，共 \(qs.count) 题"),
            systemImage: correct == qs.count ? "checkmark.seal.fill" : "list.bullet.clipboard"
          ).font(.book(.title2)).foregroundStyle(Color.ink)
          HStack(spacing: 6) {
            ForEach(qs.indices, id: \.self) { i in
              Capsule().fill(answers[i] == qs[i].answer ? Color.sea : Color.apricot).frame(
                height: 6)
            }
          }.accessibilityHidden(true)
        }.panel(.mist).id(ReaderJump.summary)
      }
    }
  }
}
