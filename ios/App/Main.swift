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
  static let paper = adaptive(0xf7f5ef, 0x101d28), sheet = adaptive(0xfffefa, 0x1b2c3b),
    ink = adaptive(0x20211f, 0xf6f2eb), sea = adaptive(0x0b4f7c, 0x9edafb),
    butter = adaptive(0xf9edc8, 0x493921), foam = adaptive(0xdceef4, 0x214761),
    navy = adaptive(0x143d52, 0x143d52), leaf = adaptive(0xcae19d, 0xcae19d),
    apricot = adaptive(0xf9e5c3, 0x483828), lilac = adaptive(0xe9e3f6, 0x39314b),
    mist = adaptive(0xe0f1fa, 0x214057)
}
extension Font {
  static func book(_ style: Font.TextStyle = .title2) -> Font {
    .system(style, design: .serif, weight: .semibold)
  }
}
extension View {
  func panel(_ color: Color = .sheet) -> some View {
    padding(18).frame(maxWidth: .infinity, alignment: .leading).background(
      color, in: RoundedRectangle(cornerRadius: 21))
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
    configuration.label.font(.headline).multilineTextAlignment(.center).padding(.horizontal, 14)
      .padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 50).foregroundStyle(
        light ? Color.sea : .navy
      ).background(light ? Color.sheet : Color.leaf, in: RoundedRectangle(cornerRadius: 16))
      .opacity(
        enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
  }
}
struct PageHeader<T: View>: View {
  let title: String, caption: String
  @ViewBuilder let tools: () -> T
  init(_ title: String, _ caption: String, @ViewBuilder tools: @escaping () -> T) {
    self.title = title
    self.caption = caption
    self.tools = tools
  }
  var body: some View {
    HStack(alignment: .center) {
      VStack(alignment: .leading, spacing: 6) {
        Text(caption.uppercased()).tracking(1.2).font(.caption.weight(.semibold)).foregroundStyle(
          Color.sea)
        Text(title).font(.book(.largeTitle)).foregroundStyle(Color.ink)
      }
      Spacer(minLength: 6)
      tools()
    }.padding(.top, 10)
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
    Text(text).font(.book()).foregroundStyle(Color.ink).frame(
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
    VoiceNote.clearOrphans()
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
          await store.start()
          store.wakeCourse()
          store.prepareDailyMaterials()
        }
        .onChange(of: store.today) { _, _ in
          store.courseDayChanged()
          store.prepareDailyMaterials()
        }
        .onChange(of: phase) { _, v in
          if v == .active {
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
  var body: some View {
    TabView(selection: $s.activeTab) {
      NavigationStack { Home() }.tabItem {
        Label(tr("Progress", "进度"), systemImage: "chart.bar.fill")
      }.tag(0)
      NavigationStack { Practice() }.tabItem {
        Label(tr("Practice", "练习"), systemImage: "rectangle.stack")
      }.tag(1)
      NavigationStack { Shelf() }.tabItem {
        Label(tr("Library", "书库"), systemImage: "books.vertical")
      }.tag(2)
      NavigationStack { Assistant(session: s.agent) }.tabItem {
        Label("Agent", systemImage: "bubble.left.and.text.bubble.right")
      }.tag(3)
    }.onChange(of: s.activeTab) { _, _ in audio.stop() }
      .fullScreenCover(item: $s.round) { round in Drill(round: round).modifier(ErrorPresenter()) }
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
