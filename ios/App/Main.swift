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
  static let paper = adaptive(0xf5f1ec, 0x101d28), sheet = adaptive(0xfffcf5, 0x1b2c3b),
    ink = adaptive(0x20211f, 0xf6f2eb), sea = adaptive(0x0b4f7c, 0x9edafb),
    butter = adaptive(0xf9edc8, 0x493921), foam = adaptive(0xdceef4, 0x214761),
    navy = adaptive(0x073d61, 0x073d61)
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
        light ? Color.sea : .white
      ).background(light ? Color.foam : Color.navy, in: RoundedRectangle(cornerRadius: 16)).opacity(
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
  @AppStorage("language") var language = "en"
  @Environment(\.scenePhase) var phase
  init() {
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
        .task { await store.start() }
        .onChange(of: phase) { _, v in
          if v == .active { store.today = Day.key() } else { audio.stop() }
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
struct Home: View {
  @EnvironmentObject var s: Store
  @State var settings = false
  @State var history = false
  @State var importing = false
  @AppStorage("freshStart") var fresh = false
  @Environment(\.locale) var locale
  var body: some View {
    let due = s.due
    let learned = s.learned
    let quota = s.quota
    let first = s.data.revision == 0 && !fresh && s.data.messages.isEmpty
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        PageHeader(
          tr("My Progress", "学习进度"),
          Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(locale))
        ) {
          Button {
            settings = true
          } label: {
            Image(systemName: "slider.horizontal.3").iconButton()
          }.accessibilityLabel(tr("Settings", "设置")).accessibilityIdentifier("settings")
        }
        VStack(alignment: .leading, spacing: 14) {
          Text(tr("New words today", "今日新词")).font(.headline)
          HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(String(learned)).font(.system(size: 54, weight: .semibold, design: .serif))
              .contentTransition(.numericText())
            Text("/ " + String(quota)).font(.book(.title))
            Spacer()
            Image(systemName: learned >= quota ? "checkmark.seal.fill" : "book.pages").font(
              .largeTitle
            ).accessibilityHidden(true)
          }
          ProgressView(value: min(Double(learned) / Double(max(1, quota)), 1)).tint(Color.navy)
          Text(
            due.isEmpty
              ? tr("All reviews complete", "今天没有待复习内容")
              : tr("\(due.count) reviews due", "还有 \(due.count) 道题需要复习")
          ).font(.subheadline.weight(.medium))
          Button {
            if !due.isEmpty {
              s.startRound(due)
            } else if learned < quota {
              s.startRound(s.newCards)
            } else {
              s.activeTab = 1
            }
          } label: {
            HStack {
              Text(
                !due.isEmpty
                  ? tr("Start review", "开始复习")
                  : learned < quota
                    ? tr("Learn new words", "学习新词") : tr("Goal reached · Practise more", "已达标，继续练习")
              )
              Spacer()
              Image(systemName: "arrow.right")
            }
          }.buttonStyle(Primary()).accessibilityIdentifier("start")
        }.foregroundStyle(Color.navy).padding(21)
          .background {
            GeometryReader { g in
              Image(
                uiImage: UIImage(
                  contentsOfFile: Bundle.main.bundleURL.appendingPathComponent("study-sky.png").path
                ) ?? UIImage()
              ).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height)
                .clipped().overlay(
                  LinearGradient(
                    colors: [Color.white.opacity(0.64), Color.white.opacity(0.06)],
                    startPoint: .leading, endPoint: .trailing))
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: 24))
        if first {
          VStack(alignment: .leading, spacing: 10) {
            Text(tr("Coming from Mac?", "用过 Mac 版？")).font(.headline)
            Text(
              tr(
                "Import before saving your first activity. Your Mac stays unchanged.",
                "请在首次保存学习数据前导入。Mac 上的数据会保留。")
            ).font(.subheadline).foregroundStyle(.secondary)
            HStack {
              Button(tr("Import progress", "导入进度")) { importing = true }
              Spacer()
              Button(tr("Start fresh", "从头开始")) { fresh = true }
            }.font(.subheadline.bold()).frame(minHeight: 44)
          }.panel(.butter)
        }
        Button {
          history = true
        } label: {
          VStack(alignment: .leading, spacing: 14) {
            HStack {
              Text(tr("Last 7 days", "最近 7 天")).font(.book())
              Spacer()
              Image(systemName: "chevron.right").font(.caption.bold())
            }
            Week()
            Divider()
            Text(
              tr(
                "\(s.first.count) of \(s.data.plan.total) words  ·  \(s.data.attempts.count) attempts",
                "词汇进度 \(s.first.count) / \(s.data.plan.total)  ·  已答 \(s.data.attempts.count) 次")
            ).font(.subheadline).foregroundStyle(.secondary)
          }.panel()
        }.buttonStyle(.plain).accessibilityIdentifier("history")
        HStack {
          SectionTitle(tr("Today’s picks", "今日精选"))
          Button {
            s.activeTab = 3
          } label: {
            Image(systemName: "bubble.left.and.text.bubble.right").iconButton()
          }.accessibilityLabel(tr("Ask Agent", "问 Agent"))
        }
        ForEach([Kind.reading, .listening], id: \.self) { kind in
          let all = s.catalog.filter { $0.kind == kind }
          if let m = all.first(where: { !s.data.completed.contains($0.id) }) ?? all.first {
            NavigationLink {
              Reader(item: m)
            } label: {
              Line(icon: kind.icon, title: m.title, detail: kind.label + " · " + (m.topic ?? ""))
                .panel()
            }.buttonStyle(.plain)
          }
        }
      }.padding(.horizontal, 20).padding(.bottom, 32)
    }.canvas().toolbar(.hidden, for: .navigationBar)
      .sheet(isPresented: $settings) { Settings() }
      .sheet(isPresented: $history) { History() }
      .studyImport($importing)
  }
}
struct Week: View {
  @EnvironmentObject var s: Store
  @Environment(\.locale) var locale
  var body: some View {
    HStack(spacing: 4) {
      ForEach(-6...0, id: \.self) { offset in
        let day = Day.add(s.today, offset)
        let count = s.data.attempts.filter { $0.day == day }.count
        VStack(spacing: 7) {
          Text((Day.date(day) ?? Date()).formatted(.dateTime.weekday(.narrow).locale(locale))).font(
            .caption.weight(.medium))
          ZStack {
            Circle().stroke(Color.secondary.opacity(0.18), lineWidth: 3)
            if count > 0 {
              Circle().trim(from: 0, to: min(1, Double(count) / Double(s.data.plan.daily))).stroke(
                Color.sea, style: StrokeStyle(lineWidth: 3, lineCap: .round)
              ).rotationEffect(.degrees(-90))
            }
            Text(count == 0 ? "·" : String(count)).font(.caption.bold()).minimumScaleFactor(0.55)
              .lineLimit(1).padding(3)
          }.frame(maxWidth: 38).aspectRatio(1, contentMode: .fit).dynamicTypeSize(
            ...DynamicTypeSize.xxxLarge)
        }.frame(maxWidth: .infinity).foregroundStyle(offset == 0 ? Color.sea : Color.ink)
          .accessibilityElement(children: .ignore).accessibilityLabel(day + " " + String(count))
      }
    }
  }
}
struct History: View {
  @EnvironmentObject var s: Store
  var body: some View {
    NavigationStack {
      List {
        ForEach(s.data.attempts.suffix(200).reversed()) { a in
          DisclosureGroup {
            Text(a.question ?? a.title)
            if let v = a.response { Text(tr("Your answer: ", "你的回答为 ") + v) }
            if let v = a.answer { Text(v).foregroundStyle(Color.sea) }
          } label: {
            VStack(alignment: .leading) {
              Text(a.title).font(.book(.headline))
              Text(a.day + " · " + a.mode.name + " · " + ratingName(a.rating)).font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        }
      }.overlay {
        if s.data.attempts.isEmpty {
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
