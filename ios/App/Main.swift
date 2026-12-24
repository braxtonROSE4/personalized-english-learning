import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

extension Color {
  static func adaptive(_ light: Int, _ dark: Int) -> Color {
    Color(
      uiColor: UIColor { traits in
        let n = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(
          red: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
          blue: CGFloat(n & 255) / 255, alpha: 1)
      })
  }
  static let paper = adaptive(0xf5f4ef, 0x101d28), sheet = adaptive(0xfffefa, 0x1b2c3b),
    ink = adaptive(0x242321, 0xf6f2eb), sea = adaptive(0x335e7b, 0x9edafb),
    butter = adaptive(0xf9edc8, 0x493921), foam = adaptive(0xdceef4, 0x214761),
    navy = adaptive(0x143d52, 0x143d52), leaf = adaptive(0xd8edae, 0xd8edae),
    apricot = adaptive(0xf9e5c3, 0x483828), lilac = adaptive(0xe9e3f6, 0x39314b),
    mist = adaptive(0xe0f1fa, 0x214057)
}
extension Font {
  static func book(_ style: Font.TextStyle = .title2) -> Font {
    let size: CGFloat =
      switch style {
      case .largeTitle: 36
      case .title: 30
      case .title2: 24
      case .title3: 22
      case .headline: 19
      case .caption, .footnote: 15
      default: 20
      }
    return .custom("PracticeEditorial430", size: size, relativeTo: style)
  }
}
extension View {
  func panel(_ color: Color = .sheet) -> some View {
    padding(18).frame(maxWidth: .infinity, alignment: .leading).background(
      color, in: RoundedRectangle(cornerRadius: 19))
  }
  func canvas() -> some View {
    frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper.ignoresSafeArea())
  }
  func iconButton() -> some View {
    frame(width: 44, height: 44).background(Color.sheet, in: Circle())
  }
}
struct Primary: ButtonStyle {
  var light = false
  @Environment(\.isEnabled) var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.body.weight(.semibold)).multilineTextAlignment(.center).padding(
      .horizontal, 14
    )
    .padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 50).foregroundStyle(
      light ? Color.ink : Color(red: 0.16, green: 0.23, blue: 0.13)
    ).background(light ? Color.sheet : Color.leaf, in: Capsule())
    .opacity(
      enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
  }
}
private enum StudyHeightKey: EnvironmentKey {
  static let defaultValue: CGFloat = 0
}
extension EnvironmentValues {
  var studyHeight: CGFloat {
    get { self[StudyHeightKey.self] }
    set { self[StudyHeightKey.self] = newValue }
  }
}
struct LearningScroll<Header: View, Content: View>: View {
  @Environment(\.dynamicTypeSize) private var type
  @ViewBuilder let header: () -> Header
  @ViewBuilder let content: () -> Content

  private var bar: some View {
    header().padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12).background(Color.paper)
  }
  var body: some View {
    VStack(spacing: 0) {
      if !type.isAccessibilitySize { bar }
      GeometryReader { viewport in
        ScrollView {
          if type.isAccessibilitySize { bar }
          content().environment(\.studyHeight, type.isAccessibilitySize ? 0 : viewport.size.height)
        }.frame(width: viewport.size.width, height: viewport.size.height).clipped()
      }
    }
  }
}

struct PageHeader<T: View>: View {
  @EnvironmentObject private var s: Store
  @Environment(\.dynamicTypeSize) private var type
  let title: String, caption: String
  let shelf: ShelfFocus
  @ViewBuilder let tools: () -> T
  init(
    _ title: String, _ caption: String, shelf: ShelfFocus = .all,
    @ViewBuilder tools: @escaping () -> T
  ) {
    self.title = title
    self.caption = caption
    self.shelf = shelf
    self.tools = tools
  }
  var body: some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 4))
    layout {
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.system(.title, design: .default, weight: .semibold)).tracking(-1.1)
          .foregroundStyle(Color.ink)
          .lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.65)
          .accessibilityAddTraits(.isHeader)
      }.frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 8) {
        tools()
        InkAgentButton(shelf: shelf)
      }
    }
  }
}
struct Line: View {
  let icon: String, title: String, detail: String
  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: icon).font(.title3).frame(width: 44, height: 44).foregroundStyle(Color.sea)
        .background(Color.foam, in: RoundedRectangle(cornerRadius: 14))
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline).foregroundStyle(Color.ink)
        if !detail.isEmpty {
          Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
        }
      }
      Spacer(minLength: 3)
      Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
    }.multilineTextAlignment(.leading).contentShape(Rectangle())
  }
}
struct SectionTitle: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).font(.title3.weight(.semibold)).tracking(-0.55).foregroundStyle(Color.ink).frame(
      maxWidth: .infinity, alignment: .leading
    ).padding(.top, 5)
  }
}
struct Close: View {
  @Environment(\.dismiss) var dismiss
  var body: some View { Button(tr("Done", "完成")) { dismiss() } }
}
struct ErrorPresenter: ViewModifier {
  @EnvironmentObject var s: Store
  func body(content: Content) -> some View {
    content.alert(
      tr("English Practice", "英语练习"),
      isPresented: Binding(get: { s.error != nil }, set: { if !$0 { s.error = nil } })
    ) {
      Button(tr("OK", "知道了")) { s.error = nil }
    } message: {
      Text(s.error ?? "")
    }
  }
}

@main struct EnglishApp: App {
  @StateObject private var store: Store
  @StateObject var audio = Speaker()
  @AppStorage("language", store: Preferences.current) var language = "en"
  @Environment(\.scenePhase) var phase
  init() {
    Font.registerEditorial()
    VoiceNote.clearOrphans()
    ExampleLibrary.adopt()
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
        _store = StateObject(
          wrappedValue: Store(
            file: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
      } else {
        _store = StateObject(wrappedValue: Store())
      }
    #else
      _store = StateObject(wrappedValue: Store())
    #endif
  }
  var body: some Scene {
    WindowGroup {
      Group {
        if store.ready {
          Root().id(language)
        } else if store.locked {
          ContentUnavailableView(
            tr("Library unavailable", "书库不可用"), systemImage: "books.vertical",
            description: Text(store.error ?? ""))
        } else {
          ProgressView(tr("Opening your books…", "正在打开书库…")).canvas()
        }
      }.environmentObject(store).environmentObject(audio).tint(Color.sea)
        .environment(\.locale, Locale(identifier: language == "zh" ? "zh-Hans" : "en_US"))
        .task {
          do { try CardService.provision() }
          catch { store.error = tr("Could not connect the picture library.", "未能配置私人图库。") }
          await store.start()
          if store.ready {
            store.receiveMacStudy()
            if let sample = store.index["单词/podium"] {
              Task { await CardService.shared.verifyConnection(sample) }
            }
            await store.drive.resume(store)
          }
          store.wakeCourse()
          store.prepareDailyMaterials()
        }
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
          if phase == .active && store.activeTab == .vocabulary && !store.showProgress {
            store.receiveMacStudy()
          }
        }
        .onChange(of: store.today) { _, _ in
          store.courseDayChanged()
          store.prepareDailyMaterials()
        }
        .onChange(of: phase) { _, v in
          if store.ready && v != .inactive {store.drive.schedule(now:true)}
          if v == .active {
            store.receiveMacStudy()
            if store.today != Day.key() {
              store.today = Day.key()
            } else {
              store.wakeCourse()
              store.prepareDailyMaterials()
            }
          } else {
            audio.stop()
          }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
          store.today = Day.key()
        }
        .onReceive(
          NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
        ) { _ in audio.stop() }
    }
  }
}
struct Root: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  private var hidesTabs: Bool { s.presentingAgent || s.round != nil }
  var body: some View {
    TabView(selection: $s.activeTab) {
      NavigationStack {
        Home().toolbar(hidesTabs ? .hidden : .automatic, for: .tabBar)
          .navigationDestination(isPresented: $s.showProgress) { ProgressPage() }
      }
        .tabItem {
          Label(LearningPage.vocabulary.title, systemImage: LearningPage.vocabulary.icon)
        }.tag(LearningPage.vocabulary)
      NavigationStack { Practice().toolbar(hidesTabs ? .hidden : .automatic, for: .tabBar) }
        .tabItem {
          Label(LearningPage.practice.title, systemImage: LearningPage.practice.icon)
        }.tag(LearningPage.practice)
      NavigationStack { LivePractice().toolbar(hidesTabs ? .hidden : .automatic, for: .tabBar) }
        .tabItem {
          Label(LearningPage.live.title, systemImage: LearningPage.live.icon)
        }.tag(LearningPage.live)
      NavigationStack {
        Notebook().toolbar(hidesTabs ? .hidden : .automatic, for: .tabBar)
          .navigationDestination(isPresented: $s.showLibrary) { Shelf() }
      }.tabItem {
        Label(LearningPage.notebook.title, systemImage: LearningPage.notebook.icon)
      }.tag(LearningPage.notebook)
    }.accessibilityHidden(hidesTabs).tint(Color.ink).onChange(of: s.activeTab) { _, _ in
      audio.stop()
    }
    .fullScreenCover(isPresented: $s.presentingAgent, onDismiss: s.agentDismissed) {
      NavigationStack { Assistant(session: s.agent) }.interactiveDismissDisabled()
        .modifier(ErrorPresenter())
        .fullScreenCover(item: $s.round) { round in Drill(round: round).modifier(ErrorPresenter())
        }
        .onAppear { audio.stop() }
    }
    .fullScreenCover(
      item: Binding(get: { s.presentingAgent ? nil : s.round }, set: { s.round = $0 })
    ) { round in Drill(round: round).modifier(ErrorPresenter()) }
    .modifier(ErrorPresenter())
  }
}
struct History: View {
  @EnvironmentObject var s: Store
  var body: some View {
    NavigationStack {
      List {
        if let days = s.data.exerciseDays, !days.isEmpty {
          Section(tr("Reading, listening and course answers", "听读和课程答题")) {
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
              HStack {
                Text(day)
                Spacer()
                Text(String(days[day, default: 0])).bold()
              }
            }
          }
        }
        if !s.data.attempts.isEmpty {
          Section(tr("Vocabulary history", "词汇练习记录")) {
            Text(
              tr(
                "Multiword entries can count towards both words and phrases. Each entry counts once per category.",
                "多词表达可以同时计入词汇和表达句型，同一类别内只计一次。")
            ).font(.footnote).foregroundStyle(.secondary)
          }
        }
        ForEach(s.data.attempts.reversed()) { a in
          DisclosureGroup {
            Text(a.question ?? a.title)
            if let v = a.response { Text(tr("Your answer: ", "你的回答为 ") + v) }
            if let v = a.answer { Text(v).foregroundStyle(Color.sea) }
          } label: {
            VStack(alignment: .leading) {
              Text(a.title).font(.book(.headline))
              Text(a.day + "   " + a.mode.name + "   " + ratingName(a.rating)).font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        }
      }.overlay {
        if s.data.attempts.isEmpty && (s.data.exerciseDays ?? [:]).isEmpty {
          ContentUnavailableView(tr("No practice yet", "暂无练习"), systemImage: "clock")
        }
      }.navigationTitle(tr("History", "历史记录")).toolbar { Close() }
    }
  }
}
extension View {
  func studyImport(_ show: Binding<Bool>) -> some View { modifier(ImportStudy(show: show)) }
}
struct ImportStudy: ViewModifier {
  @EnvironmentObject var s: Store
  @Binding var show: Bool
  func body(content: Content) -> some View {
    content.fileImporter(isPresented: $show, allowedContentTypes: [.json]) { result in
      do {
        let url = try result.get()
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        try s.importStudy(Data(contentsOf: url, options: .mappedIfSafe))
      } catch { s.error = error.localizedDescription }
    }
  }
}
