import SwiftUI

struct Home: View {
  @EnvironmentObject var s: Store
  @AppStorage("listenFirst", store: Preferences.current) private var listenFirst = false
  @State private var showStudyDay = false
  @State private var gallery = false
  @State private var settings = false
  @State private var importing = false
  @State private var history = false
  private enum ProfileEntry: String, Identifiable {
    case welcome, edit
    var id: String { rawValue }
  }
  @State private var profileEntry: ProfileEntry?
  @State private var practice = [TaskCard]()
  @State private var prompt = ""
  @AppStorage("freshStart", store: Preferences.current) var fresh = false
  var body: some View {
    VStack(spacing: 0) {
      header.dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.vertical, 8)
      GeometryReader { area in
        TodayFeature(cards: s.todayCards)
          .environment(\.studyHeight, area.size.height)
          .frame(width: area.size.width, height: area.size.height)
      }
    }.padding(.horizontal, 20)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .canvas().toolbar(.hidden, for: .navigationBar)
      .onChange(of: s.listKeys, initial: true) { _, keys in
        if !keys.contains(s.dailySource) { s.setSource("") }
      }
      .navigationDestination(isPresented: $showStudyDay) { StudyDayView() }
      .sheet(isPresented: $gallery) { WordImageGallery() }
      .sheet(isPresented: $settings) { Settings() }
      .sheet(isPresented: $history) { History() }
      .onAppear {
        guard !fresh else { return }
        fresh = true
        if s.canImport && s.data.plan == Plan() && s.data.revision == 0 {
          profileEntry = .welcome
        }
      }
      .sheet(item: $profileEntry, onDismiss: {
        if !practice.isEmpty { s.startRound(practice); practice = [] }
        if !prompt.isEmpty { s.openTutor(prompt); prompt = "" }
      }) { entry in
        ProfileSheet(fresh:$fresh,practice:$practice,question:$prompt,welcome:entry == .welcome)
      }
      .studyImport($importing)
  }
  var header: some View {
    HStack(spacing: 12) {
      Button { s.showProgress = true } label: {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 6) {
            Image(systemName: "chart.bar").imageScale(.small)
            Text(tr("Progress", "进度"))
          }.padding(.horizontal, 7)
          Text(tr("Progress", "进度")).minimumScaleFactor(0.7).padding(.horizontal, 6)
        }.headerPill(expanded: true)
      }.buttonStyle(.plain).accessibilityIdentifier("open-progress")
        .accessibilityLabel(tr("Progress", "进度"))
      wordMenu
      InkAgentButton(expanded: true)
    }
  }

  private var wordMenu: some View {
    Menu {
      Button { showStudyDay = true } label: {
        Label(tr("Today", "今天") + "   " + s.wordProgress, systemImage: "calendar")
      }.accessibilityIdentifier("study-day")
      Text(s.loadSummary)
      Menu {
        ForEach(s.listKeys, id: \.self) { key in
          Button { s.setSource(key) } label: {
            if s.dailySource == key { Label(s.listName(key),systemImage:"checkmark") }
            else { Text(s.listName(key)) }
          }
        }
      } label: { Label(tr("Choose a list", "选择词库"), systemImage: "rectangle.stack") }
      Button { profileEntry = .edit } label: {
        Label(tr("My Profile", "个人资料"),systemImage:"person.crop.circle")
      }.accessibilityIdentifier("choose-interests")
      if InkShelf.auditUI && WordPhotos.enabled {
        Button { gallery = true } label: {
          Label(tr("Word images", "单词图集"),systemImage:"photo.on.rectangle")
        }.accessibilityIdentifier("word-gallery")
      }
      Button { s.openShelf() } label: {
        Label(tr("Library & import", "书库与导入"),systemImage:"books.vertical")
      }.accessibilityIdentifier("word-library")
      if s.canImport { Button(tr("Import progress", "导入进度")) { importing = true } }
      Button { listenFirst.toggle() } label: {
        Label(listenFirst ? tr("Show words first","先看单词") : tr("Listen first","先听发音"),systemImage:"ear")
      }.accessibilityIdentifier("listen-first")
      if !s.due.isEmpty {
        Button {
          s.startRound(s.due)
        } label: {
          Label(
            tr("Review due words", "复习到期词汇") + " · \(s.due.count)",
            systemImage: "arrow.clockwise")
        }.accessibilityIdentifier("menu-due")
      }
      Divider()
      Button {
        history = true
      } label: {
        Label(tr("History", "历史记录"), systemImage: "clock")
      }
      Button {
        settings = true
      } label: {
        Label(tr("Settings", "设置"), systemImage: "gearshape")
      }.accessibilityIdentifier("settings")
    } label: {
      HStack(spacing: 6) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 6) {
            Image(systemName: "rectangle.stack").imageScale(.small)
            Text(tr("Words", "词库"))
          }
          Text(tr("Words", "词库")).minimumScaleFactor(0.75)
        }
        Image(systemName: "chevron.down").font(.caption.weight(.semibold))
      }.padding(.horizontal, 7).headerPill(expanded: true)
    }.accessibilityLabel(tr("Today’s words", "今日词汇"))
      .accessibilityIdentifier("word-menu")
  }
}

struct TodayContent: View {
  @EnvironmentObject private var s: Store
  @Environment(\.dynamicTypeSize) var type
  @State private var details = false
  var body: some View {
    let cards = s.todayCards
    let item = cards.first?.item ?? s.todayWords.first
    let reading = s.dayMaterial(.reading)
    let listening = s.dayMaterial(.listening)
    Button {
      s.openAgent(question: s.vocabularyQuestion(item))
    } label: {
      HStack(spacing: 12) {
        InkMark(size: 34)
        VStack(alignment: .leading, spacing: 3) {
          Text(s.vocabularyQuestion(item)).font(.headline).foregroundStyle(Color.ink).lineLimit(
            type.isAccessibilitySize ? nil : 2)
          Text("Ask").font(.subheadline).foregroundStyle(Color.sea)
        }
        Spacer(minLength: 2)
        Image(systemName: "chevron.right").font(.footnote.bold())
      }.padding(.horizontal, 16).padding(.vertical, 14).background(
        Color.mist, in: RoundedRectangle(cornerRadius: 19)
      ).multilineTextAlignment(.leading)
    }.accessibilityIdentifier("ask-tutor")
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    layout {
      if let m = reading {
        NavigationLink {
          Reader(item: m)
        } label: {
          skill("book", tr("Reading", "阅读"), m.readingDuration, .apricot)
        }.accessibilityIdentifier("today-read")
      }
      if let m = listening {
        NavigationLink {
          Reader(item: m)
        } label: {
          skill("headphones", tr("Listening", "听力"), m.readingDuration, .lilac)
        }.accessibilityIdentifier("today-listen")
      }
      NavigationLink {
        if let drill = s.learner.drills.first {
          DrillView(id: drill.id)
        } else {
          CourseHub(
            seed: tr("Practise speaking with me about ", "我想练习如何用英语谈论") + s.data.plan.interest)
        }
      } label: {
        skill("mic", tr("Speaking", "口语"), tr("Conversation", "对话"), .mist)
      }.accessibilityIdentifier("today-speak")
    }.buttonStyle(.plain)
  }
  func skill(_ icon: String, _ title: String, _ time: String, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Image(systemName: icon).font(.title3).frame(height: 24).padding(.bottom, 5)
      Text(title).font(.subheadline.weight(.semibold)).lineLimit(type.isAccessibilitySize ? nil : 1)
        .minimumScaleFactor(0.76)
      Text(time).font(.footnote).foregroundStyle(.secondary)
    }.padding(.vertical, 11).padding(.horizontal, 13).frame(
      maxWidth: .infinity, alignment: .leading
    )
    .background(color, in: RoundedRectangle(cornerRadius: 18)).foregroundStyle(Color.ink)
  }
}
struct StoryRow: View {
  let m: Material
  var body: some View {
    NavigationLink {
      Reader(item: m)
    } label: {
      HStack(spacing: 13) {
        PhotoPlate(item: m).frame(width: 56, height: 56).clipShape(
          RoundedRectangle(cornerRadius: 12))
        VStack(alignment: .leading, spacing: 5) {
          Text([m.topic, m.kind.label].compactMap { $0 }.joined(separator: "  ·  ")).font(.footnote)
            .foregroundStyle(.secondary).lineLimit(1)
          Text(m.title).font(.book(.headline)).lineLimit(2).foregroundStyle(Color.ink)
        }
        Spacer(minLength: 2)
        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.sea)
      }.padding(11).background(Color.sheet, in: RoundedRectangle(cornerRadius: 18))
    }.buttonStyle(.plain)
  }
}

private struct ExampleBottom: PreferenceKey {
  static let defaultValue: Anchor<CGPoint>? = nil
  static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
    value = nextValue() ?? value
  }
}

// A second tap can land on a rating while Show meaning is being replaced.
// No animation callback owns the ability to answer.
struct WordReveal {
  let cardID: String
  let opened: ContinuousClock.Instant

  func accepts(_ id: String, at now: ContinuousClock.Instant) -> Bool {
    id == cardID && now >= opened.advanced(by: .milliseconds(230))
  }
}

private struct WordChange<Content: View>: View {
  let id: String
  @ViewBuilder let content: () -> Content
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    // Each departing page retains its original content while the next one moves in.
    let page = AnyTransition.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
    ZStack(alignment: .top) {
      content().id(id).transition(reduceMotion ? .opacity : page)
    }
    .animation(reduceMotion ? .linear(duration: 0.10)
      : .timingCurve(0.28, 0.76, 0.28, 1, duration: 0.28), value: id)
    .clipped()
  }
}

struct TodayFeature: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  @Environment(\.dynamicTypeSize) var type
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var revealed: WordReveal?
  @State private var hintNumber = 0
  @State private var showingHint = false
  @Environment(\.studyHeight) private var studyHeight
  @AppStorage("listenFirst", store: Preferences.current) private var listenFirst = false
  @State private var fullMeaning = false
  @State private var examples = false
  @State private var chosen: String?
  @State private var entryNote = false
  @AppStorage(PhotoAgent.refresh, store: Preferences.current) private var photoRevision = 0
  @AppStorage(PhotoAgent.automatic, store: Preferences.current) private var onlinePhotos = false
  @AppStorage(CardService.enabled, store: Preferences.current) private var useServer = false
  @AppStorage(CardService.address, store: Preferences.current) private var cardServer = ""
  @State private var currentLookup = false
  private func showing(_ item: Material, sentence: String) -> Material {
    var face = item
    face.example = sentence
    return face
  }
  var cards: [TaskCard]
  var body: some View {
    VStack(spacing: 0) {
      if let card = cards.first {
        let m = card.item
        let flipped = revealed?.cardID == card.id
        let canGuide = !flipped && !listenFirst
        let compact = studyHeight < 515 || type.isAccessibilitySize || m.title.count > 32
        let face = showing(m, sentence: chosen ?? m.firstExample)
        let illustrated = useServer && !cardServer.isEmpty &&
          !Preferences.current.bool(forKey: PhotoBrief.hiddenKey(face))
        let isNew = s.first[m.id] == nil && s.data.memory[Memory.key(m.id,.meaning)] == nil
        let original = isNew && chosen == nil && !listenFirst ? s.realLine(face) : nil
        let sentence = original?.studySentence ?? chosen ?? m.firstExample
        VStack(spacing: 0) {
          WordChange(id: card.id) {
            ScrollView(.vertical, showsIndicators: flipped) {
              VStack(spacing: compact ? 8 : 14) {
                Group {
                if listenFirst && !flipped {
                Button { play(m.title) } label: {
                  VStack(spacing: 18) {
                    Image(systemName: audio.playing ? "stop.fill" : "waveform").font(.system(size: 46))
                    Text(tr("Listen again", "再听一次")).font(.headline)
                  }.frame(maxWidth: .infinity,minHeight: compact ? 120 : 272)
                    .background(InkPaper(color: InkUI.blue, radius: 58))
                }.accessibilityIdentifier("listen-again")
                  .task(id: card.id) { if s.activeTab == .vocabulary && !s.presentingAgent { audio.play(m.title) } }
              } else {
                if compact && !illustrated {
                  Button { play(m.title) } label: {
                    HStack {
                      Text(m.title).font(InkUI.read(47)).lineLimit(2).minimumScaleFactor(0.4)
                      Image(systemName: "speaker.wave.2")
                    }.padding(16).frame(maxWidth: .infinity, minHeight: 108)
                      .background(InkPaper(color: InkUI.blue, radius: 32))
                  }.buttonStyle(.plain)
                } else {
                  InkWordCard(item: face) { play(m.title) }
                }
              }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("study-headword")
                .overlay(alignment: .topTrailing) {
                  if flipped {
                    Button { withAnimation(studyMotion) { revealed = nil } } label: {
                      Image(systemName: "eye.slash").font(.body).foregroundStyle(Color.sea)
                        .frame(width: 36,height:36).background(Color.sheet.opacity(0.88),in:Circle())
                        .frame(width:44,height:44).contentShape(Rectangle())
                    }.buttonStyle(.plain).padding(.top,compact ? 2 : 36).padding(.trailing,14)
                      .accessibilityLabel(tr("Hide meaning","隐藏释义")).accessibilityIdentifier("hide-meaning")
                  }
                }
                if flipped {
                  WordAnswer(item:m,sentence:sentence,compact:compact,active:!fullMeaning,open:{fullMeaning=true})
                    .id([card.id,sentence])
                    .transition(.studyReveal(reduceMotion: reduceMotion))
                } else if !listenFirst {
                VStack(spacing: compact ? 4 : 14) {
                if !sentence.clean.isEmpty {
                  let exampleHeight: CGFloat = compact
                    ? min(144, max(72, studyHeight - (s.deferredReviews > 0 ? 318 : 282)))
                    : min(sentence.count > 115 ? 184 : 112, max(60, studyHeight - (s.deferredReviews > 0 ? 508 : 470)))
                  ViewThatFits(in: .vertical) {
                    StudyText(sentence, source: m.title, size: sentence.count > 80 || original?.isMeme == true ? 21 : 24, centered: true, highlight: m.title)
                    StudyText(sentence, source: m.title, size: 18, centered: true, highlight: m.title)
                    Button { examples = true } label: {
                      Text(sentence).font(.editorial(18)).lineLimit(3).multilineTextAlignment(.center)
                    }
                  }.frame(maxWidth: .infinity, maxHeight: exampleHeight)
                }
                HStack(spacing: 0) {
                  Button { examples = true } label: {
                    Label(tr("Examples", "例句"), systemImage: "text.quote")
                      .padding(.leading, 16).padding(.trailing, 12)
                      .frame(minHeight: 44).contentShape(Rectangle())
                  }.accessibilityIdentifier("word-examples")
                  Divider().frame(height: 18)
                  Menu {
                    Button(tr("Look up", "查词")) { currentLookup = true }
                    Button(tr("My note", "我的笔记")) { entryNote = true }
                    Button(tr("Live Chat", "用它对话")) { s.openLive(m) }.accessibilityIdentifier("word-live")
                    if (useServer && !cardServer.isEmpty) ||
                      s.photoBrief(face, includeHidden: true).map({ $0.bundled != nil || onlinePhotos && !$0.localOnly }) == true {
                      let key = PhotoBrief.hiddenKey(m)
                      let hidden = Preferences.current.bool(forKey: key)
                      Button {
                        Preferences.current.set(!hidden, forKey: key)
                        photoRevision += 1
                        if hidden { s.prepareWordPhotos() }
                      } label: {
                        Label(
                          hidden ? tr("Show photo", "恢复配图") : tr("Hide photo for this word", "这个词不配图"),
                          systemImage: hidden ? "photo" : "eye.slash")
                      }.accessibilityIdentifier("word-photo-toggle")
                    }
                    if chosen != nil { Button(tr("Use original", "恢复原句")) { chosen = nil } }
                  } label: {
                    Image(systemName: "ellipsis").frame(width: 46, height: 44).contentShape(Rectangle())
                  }.id(photoRevision).accessibilityIdentifier("word-options").accessibilityLabel(tr("More","更多"))
                }.font(.subheadline.weight(.medium)).foregroundStyle(Color.sea)
                  .buttonStyle(.plain).background(Color.ink.opacity(0.045), in: Capsule())
                }.transition(.studyReveal(reduceMotion: reduceMotion))
                }
              }
              .frame(maxWidth:.infinity,alignment:.top)
              .anchorPreference(key: ExampleBottom.self, value: .bottom) { $0 }
            }
            .scrollDisabled(!flipped && !illustrated)
            .scrollBounceBehavior(.basedOnSize)
            .mask {
              VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                  .frame(height: 22)
              }
            }
          }
          .padding(.bottom, 8)
          .overlayPreferenceValue(ExampleBottom.self) { bottom in
            if canGuide, let bottom {
              GeometryReader { area in
                // Only the space left over below the actual content can reveal the word.
                let height = area.size.height - area[bottom].y
                if height > 0 {
                  revealSpace(card)
                    .frame(height: height)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
              }
            }
          }
          .contentShape(Rectangle())
          .simultaneousGesture(meaningSwipe, including: canGuide ? .all : .subviews)
          .sheet(isPresented: $fullMeaning) {
            NavigationStack {
              WordDeepDive(item: m, sentence: sentence, chosen: $chosen)
            }.presentationDragIndicator(.visible)
          }
          .sheet(isPresented: $examples) { ExampleEditor(item:m,chosen:$chosen) }
          .sheet(isPresented: $entryNote) { Note(item:m) }
          .sheet(isPresented: $currentLookup) {
            NavigationStack {
              DictionaryView(query:m.title, sentence:sentence, origin:"Vocabulary").toolbar { Close() }
            }
          }
          let footerSpacing: CGFloat = compact ? 6 : 14
          VStack(spacing: 0) {
            if s.deferredReviews > 0 {
              Button {
                s.openAgent(question:tr("How should I catch up without exceeding today’s goal?", "怎样在不超过每天目标的情况下补完复习？"))
              } label: {
                HStack(spacing:6) {
                  InkMark(size:20)
                  Text(tr("\(s.reviewWords.count) reviews left · \(s.deferredReviews) for later","今天还复习 \(s.reviewWords.count) 个 · \(s.deferredReviews) 个顺延"))
                  Image(systemName:"chevron.right").font(.caption2)
                }.font(.footnote.weight(.medium)).foregroundStyle(Color.sea)
              }.accessibilityIdentifier("backlog-plan")
            }
            let n = min(10, max(1, s.dailyLimit - (s.wordsDone / 10) * 10))
            HStack(spacing: 7) {
              ForEach(0..<n, id: \.self) { i in
                Capsule().fill(
                  i < s.wordsDone % 10
                    ? Color.sea : i == s.wordsDone % 10 ? Color.ink : Color.ink.opacity(0.13)
                )
                .frame(width: i == s.wordsDone % 10 ? 18 : 6, height: 6)
              }
            }.accessibilityElement(children: .ignore).accessibilityLabel(
              "\(s.wordsDone) / \(s.dailyLimit)"
            )
            .opacity(showingHint && canGuide ? 0 : 1)
            .allowsHitTesting(false)
            .frame(maxWidth: .infinity)
            .overlay {
              if showingHint && canGuide {
                Label(tr("Tap below to see the meaning", "轻点下方按钮查看释义"), systemImage: "arrow.down")
                  .font((compact && s.deferredReviews > 0 ? Font.caption2 : .footnote).weight(.semibold))
                  .foregroundStyle(Color.sea)
                  .lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                  .offset(y: compact && s.deferredReviews == 0 ? -8 : 0)
                  .accessibilityIdentifier("meaning-swipe-hint")
                  .allowsHitTesting(false)
              }
            }
            .padding(.top, s.deferredReviews > 0 ? footerSpacing : 0)
            .padding(.bottom, footerSpacing)
            .background {
              if canGuide { revealSpace(card) }
            }
            wordActions(card, flipped: flipped, sentence:sentence)
              .frame(minHeight: 53)
          }
          .padding(.bottom, 12)
          .layoutPriority(3)
          .contentShape(Rectangle())
          // A drag ending inside the wide reveal button must cancel its tap.
          .highPriorityGesture(meaningSwipe, including: canGuide ? .all : .subviews)
        }.frame(maxWidth:.infinity, maxHeight:.infinity)
          .task(id: hintNumber) {
            guard showingHint else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            showingHint = false
          }
          .onChange(of: listenFirst) { showingHint = false }
          .onDisappear { showingHint = false }
      } else {
        VStack(spacing: 18) {
          InkMark(size: 86, mood: "happy")
          Text(
            s.wordsDone >= s.dailyLimit
              ? tr("Today’s words are done.", "今日词汇已完成") : tr("Time for a new list.", "换一组词试试")
          ).font(InkUI.read(30))
          if s.data.mac != nil {
            Text(tr("Today · \(s.wordsDone) / \(s.dailyLimit)", "今日已学 \(s.wordsDone) / \(s.dailyLimit)"))
              .font(.headline.monospacedDigit())
            Text(tr("\(s.first.count) of \(s.data.plan.total.formatted()) words studied",
                    "累计已学 \(s.first.count) / \(s.data.plan.total.formatted()) 个词")).font(.subheadline)
          } else { Text(s.pace).font(.subheadline) }
          if let article = s.pendingMacReading {
            Text(tr("Continue reading", "继续阅读")).font(.headline)
            StoryRow(m: article).accessibilityIdentifier("mac-reading")
          }

        }.multilineTextAlignment(.center).padding(24).background(
          InkPaper(color: InkUI.blue, radius: 36))
      }
    }.foregroundStyle(Color.ink).frame(maxWidth:.infinity,maxHeight:.infinity)
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .modifier(CardLookahead(cards: cards[...], sentence: chosen,
        active: s.activeTab == .vocabulary && !s.showProgress && !s.presentingAgent && s.round == nil))
      .onChange(of: cards.first?.item.id) { old, _ in
        if let old { s.photoExamples.removeValue(forKey: old) }
        showingHint = false
        revealed = nil
        chosen = nil
      }
      .onChange(of: chosen) { _, value in
        guard let m = cards.first?.item else { return }
        s.photoExamples[m.id] = value
        s.prepareTranslations(progress: true)
        if value != nil { s.prepareWordPhotos(replace:true) }
      }
  }
  private var meaningSwipe: some Gesture {
    DragGesture(minimumDistance: 20).onEnded { drag in
      let dx = abs(drag.translation.width)
      guard dx >= 44, dx > abs(drag.translation.height) * 1.5 else { return }
      hintNumber += 1
      showingHint = true
    }
  }

  private func revealSpace(_ card: TaskCard) -> some View {
    Color.clear.contentShape(Rectangle())
      .onTapGesture { reveal(card) }
      .accessibilityHidden(true)
  }

  private func reveal(_ card: TaskCard) {
    guard revealed == nil, s.todayCards.first?.id == card.id else { return }
    showingHint = false
    withAnimation(studyMotion) { revealed = WordReveal(cardID: card.id, opened: .now) }
  }

  @ViewBuilder
  private func wordActions(_ card: TaskCard, flipped: Bool, sentence:String) -> some View {
    let m = card.item
    if flipped {
      HStack(spacing: 8) {
        ForEach(1...3, id: \.self) { n in
          Button {
            guard revealed?.accepts(card.id, at: .now) == true,
              s.todayCards.first?.id == card.id else { return }
            if s.record(
              card, n, question: m.title, response: nil, answer: m.definition, correct: nil)
            {
              audio.stop()
              chosen = nil
              revealed = nil
            }
          } label: {
            VStack(spacing: 2) {
              Text([tr("Don’t know","不认识"),tr("Unsure","不熟"),tr("Know it","认识")][n-1]).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.65)
              let days = Day.distance(s.today,s.project(card,n).due)
              Text(days == 1 ? tr("Tomorrow","明天") : tr("In \(days) days","\(days) 天后")).font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(Color.ink.opacity(0.68))
            }.frame(maxWidth: .infinity, minHeight: 53)
              .background(WordAnswer.grades[n - 1], in: RoundedRectangle(cornerRadius: 13, style: .continuous))
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityIdentifier("home-rate-\(n)")
        }
      }.transition(.opacity.animation(.easeInOut(duration: 0.15)))
    } else {
      HStack(spacing: 11) {
        Button {
          s.bookmark(m)
        } label: {
          Image(systemName: s.data.saved.contains(m.id) ? "bookmark.fill" : "bookmark")
            .frame(width: 53, height: 53).background(Color.sheet, in: Circle())
        }.accessibilityIdentifier("home-save").accessibilityLabel(tr("Save word", "收藏单词"))
          .accessibilityValue(s.data.saved.contains(m.id) ? tr("Saved", "已收藏") : "")
        Button {
          reveal(card)
        } label: {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
              Text(tr("Show meaning", "查看释义"))
              Image(systemName: "arrow.right")
            }
            Text(tr("Show meaning", "查看释义")).minimumScaleFactor(0.8)
              .lineLimit(type.isAccessibilitySize ? nil : 1)
          }.frame(minHeight: 29)
        }.buttonStyle(Primary()).accessibilityIdentifier("home-meaning")
          .overlay {
            if showingHint {
              Capsule().strokeBorder(Color.sea, lineWidth: 2).allowsHitTesting(false)
            }
          }
          .keyframeAnimator(initialValue: CGFloat.zero, trigger: hintNumber) { [reduceMotion] button, offset in
            button.offset(x: reduceMotion ? 0 : offset)
          } keyframes: { _ in
            CubicKeyframe(-5, duration: 0.06)
            CubicKeyframe(4, duration: 0.09)
            CubicKeyframe(-2, duration: 0.08)
            CubicKeyframe(0, duration: 0.07)
          }
        Button {
          play(listenFirst || sentence.clean.isEmpty ? m.title : sentence)
        } label: {
          Image(systemName: audio.playing ? "stop.fill" : "waveform").frame(
            width: 53, height: 53
          ).background(Color.sheet, in: Circle())
        }.accessibilityLabel(tr("Play example", "播放例句")).accessibilityIdentifier(
          "play-example")
      }.foregroundStyle(Color.ink)
        .transition(.opacity.animation(.easeInOut(duration: 0.15)))
    }
  }
  private var studyMotion: Animation { reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.34) }
  private func play(_ text: String) { if audio.playing { audio.stop() } else { audio.play(text) } }
}

struct Activity {
  var days: [String: Int], phrases: Int, streak = 0
  init(_ a: Archive, today: String) {
    days = a.exerciseDays ?? [:]
    var seen = Set<String>()
    for item in a.attempts {
      days[item.day, default: 0] += 1
      if ["spoken/", "usage/", "句/", "式/", "用/"].contains(where: item.item.hasPrefix)
        || item.title.contains(" ")
      {
        seen.insert(item.item)
      }
    }
    phrases = seen.count
    var d = days[today] == nil ? Day.add(today, -1) : today
    while (days[d] ?? 0) > 0 {
      streak += 1
      d = Day.add(d, -1)
    }
  }
}
struct Heatmap: View {
  let days: [String: Int], today: String
  let colors: [Color] = [
    .adaptive(0xeae8e1, 0x314555), .adaptive(0xd4f3fa, 0x387691), .adaptive(0x99dff3, 0x549abd),
    .adaptive(0x62c7ec, 0x77c6ed), .adaptive(0x2ba7db, 0x9bdefa),
  ]
  var body: some View {
    let gap = 7 - Day.calendar.component(.weekday, from: Day.date(today) ?? Date())
    HStack(spacing: 4) {
      ForEach(0..<15, id: \.self) { col in
        VStack(spacing: 4) {
          ForEach(0..<7, id: \.self) { row in
            let n = col * 7 + row - 104 + gap
            let count = days[Day.add(today, n), default: 0]
            let step = count == 0 ? 0 : count < 5 ? 1 : count < 15 ? 2 : count < 40 ? 3 : 4
            RoundedRectangle(cornerRadius: 3).fill(n > 0 ? .clear : colors[step]).aspectRatio(
              1, contentMode: .fit
            )
            .overlay {
              if n == 0 {
                RoundedRectangle(cornerRadius: 3).strokeBorder(Color.sea, lineWidth: 1.6)
              }
            }
          }
        }
      }
    }.accessibilityElement(children: .ignore).accessibilityLabel(
      tr("Answers today: ", "今日答题 ") + String(days[today, default: 0]))
  }
}

extension Store {
  func listName(_ key: String) -> String {
    switch key {
    case "": return tr("For You", "为你推荐")
    case "general": return tr("General English", "通用英语")
    case "personal": return tr("My additions", "我的材料")
    default: return key.hasPrefix("list/") ? String(key.dropFirst(5)) : key.uppercased()
    }
  }
  var listKeys: [String] {
    ["", "general", "ielts", "toefl", "ai", "personal"]
      + (data.lists ?? [:]).keys.sorted().map { "list/" + $0 }
  }
}
