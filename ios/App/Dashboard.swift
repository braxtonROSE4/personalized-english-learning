import SwiftUI

struct Home: View {
  @EnvironmentObject var s: Store
  @State var settings = false
  @State var history = false
  @State var importing = false
  @State var focus = false
  @AppStorage("freshStart", store: Preferences.current) var fresh = false
  var list: String { s.dailySource }
  @Environment(\.locale) var locale
  @Environment(\.dynamicTypeSize) var type
  var body: some View {
    let due = s.due
    let quota = s.dailyLimit
    let learned = s.learned
    let cards = s.schedule.cards
    let stats = Activity(s.data, today: s.today)
    let topics = s.interests
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        PageHeader(
          tr("My Progress", "学习进度"),
          Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(locale))
        ) {
          Button {
            focus = true
          } label: {
            FocusIcon()
          }.accessibilityLabel(tr("Focus timer", "专注计时")).accessibilityIdentifier("timer")
          Button {
            settings = true
          } label: {
            Image(systemName: "slider.horizontal.3").iconButton()
          }.accessibilityLabel(tr("Settings", "设置")).accessibilityIdentifier("settings")
        }
        if !fresh && s.canImport {
          VStack(alignment: .leading, spacing: 9) {
            Text(tr("Make it yours", "从你感兴趣的内容开始")).font(.book(.title3))
            Text(
              tr(
                "Try a starter list, or set a topic and ask your Agent for a lesson. Import Mac progress before your first activity. It replaces your plan.",
                "可以先试内置词库，也可以设定话题，让 Agent 出题。首次学习前可导入 Mac 进度，导入会替换当前计划。")
            ).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            HStack {
              Button(tr("Import progress", "导入进度")) { importing = true }.frame(minHeight: 44)
              Spacer()
              Button(tr("Start fresh", "从头开始")) { fresh = true }.frame(minHeight: 44)
            }.font(.subheadline.bold())
          }.panel(.mist)
        }
        TutorBar()
        if s.course != nil { CourseLink() }
        VStack(alignment: .leading, spacing: 15) {
          HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
              Text(tr("New words today", "今日新词")).font(.headline)
              HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(String(learned)).font(.system(.largeTitle, design: .serif, weight: .bold))
                  .contentTransition(.numericText())
                Text("/ " + String(quota)).font(.book())
              }
            }
            Spacer()
            Button {
              settings = true
            } label: {
              Label(tr("Word plan", "词汇计划"), systemImage: "pencil").font(.subheadline.bold())
                .padding(
                  .horizontal, 14
                ).frame(minHeight: 44).background(.white.opacity(0.76), in: Capsule())
            }
          }
          if !due.isEmpty {
            Button {
              s.startRound(due)
            } label: {
              HStack {
                Image(systemName: "arrow.clockwise")
                Text(tr("Review", "复习"))
                Spacer()
                Text(String(due.count))
                Image(systemName: "chevron.right").font(.caption.bold())
              }.font(.headline).frame(minHeight: 44)
            }.accessibilityIdentifier("review-due")
          }
          Button {
            if cards.isEmpty { s.activeTab = 1 } else { s.startRound(cards) }
          } label: {
            HStack {
              Text(
                !cards.isEmpty
                  ? tr("Learn new words", "学习新词")
                  : learned >= quota
                    ? (s.availableMinutes != nil
                      ? tr("Review today’s plan", "查看今日安排") : tr("Keep practising", "目标已完成，继续练习"))
                    : tr("Choose another list", "切换词库"))
              Spacer()
              Image(systemName: "arrow.right")
            }
          }.buttonStyle(Primary()).accessibilityIdentifier("start")
          if list != "" { Text(s.sourceCaption).font(.footnote.bold()) }
          if let minutes = s.availableMinutes {
            Text(
              tr(
                "Today only · \(minutes) min · usual target \(s.quota)",
                "仅今天 \(minutes) 分钟 · 原目标 \(s.quota) 词")
            ).font(.footnote)
            if s.dailyLimit < s.quota {
              Text(
                tr(
                  "Time reserved for reviews and study · \(s.quota-s.dailyLimit) words deferred",
                  "已留出复习和课程时间 · 延后 \(s.quota-s.dailyLimit) 个新词")
              ).font(.footnote.bold())
            }
            Text(s.pace).font(.footnote)
          }
        }.foregroundStyle(Color.navy).padding(20).background {
          GeometryReader { g in
            Image(
              uiImage: UIImage(
                contentsOfFile: Bundle.main.bundleURL.appendingPathComponent("study-sky.png").path)
                ?? UIImage()
            )
            .resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
            .overlay(
              LinearGradient(
                colors: [Color.white.opacity(0.64), Color.white.opacity(0.04)],
                startPoint: .leading, endPoint: .trailing))
          }
        }.clipShape(RoundedRectangle(cornerRadius: 25))
        FocusDetail()
        LessonQueue()
        if s.course == nil { CourseLink() }
        if list.isEmpty && !topics.isEmpty && !cards.isEmpty
          && !cards.contains(where: { s.matches($0.item, topics) })
        {
          Button {
            s.activeTab = 3
          } label: {
            Line(
              icon: "sparkles", title: tr("Create words for your interests", "按兴趣生成新词"),
              detail: tr("No new matches. Other words are ready above.", "没有匹配的新词，上方暂用其他词。")
            ).panel()
          }.buttonStyle(.plain)
        }
        let layout =
          type.isAccessibilitySize
          ? AnyLayout(VStackLayout(spacing: 8))
          : AnyLayout(HStackLayout(alignment: .top, spacing: 9))
        layout {
          stat(tr("Words", "词汇"), s.first.count, "book.closed.fill", .apricot)
          stat(tr("Phrases", "表达句型"), stats.phrases, "quote.opening", .lilac)
          stat(tr("Day streak", "连续天数"), stats.streak, "flame.fill", .mist)
        }
        Button {
          history = true
        } label: {
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Text(tr("Study activity", "学习记录")).font(.book(.title3))
              Spacer()
              Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.sea)
            }
            Heatmap(days: stats.days, today: s.today)
            HStack {
              Text(tr("15 weeks of answers", "最近 15 周答题记录"))
              Spacer()
              Text(tr("Today: ", "今天 ") + String(stats.days[s.today, default: 0]))
            }.font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
              Text(tr("Vocabulary goal", "词汇目标"))
              Spacer()
              Text("\(s.first.count) / \(s.data.plan.total)").monospacedDigit().bold()
            }.font(.subheadline)
          }.panel()
        }.buttonStyle(.plain).accessibilityIdentifier("history")
        HStack {
          SectionTitle(tr("Your lessons", "今日课程"))
          Button {
            s.activeTab = 3
          } label: {
            Label(tr("Create", "定制"), systemImage: "sparkles").font(.subheadline.bold()).fixedSize()
              .frame(minHeight: 44)
          }
        }
        TopicLessons()
        ForEach([Kind.reading, .listening], id: \.self) { k in
          if let m = s.pick(k) {
            NavigationLink {
              Reader(item: m)
            } label: {
              Line(icon: k.icon, title: m.title, detail: k.label + "   " + (m.topic ?? "")).panel()
            }.buttonStyle(.plain)
          }
        }
      }.padding(.horizontal, 20).padding(.bottom, 32)
    }.canvas().toolbar(.hidden, for: .navigationBar).onChange(of: s.listKeys, initial: true) {
      _, keys in if !keys.contains(list) { s.setSource("") }
    }
    .sheet(isPresented: $settings) { Settings() }
    .sheet(isPresented: $history) { History() }
    .sheet(isPresented: $focus) { FocusPanel().presentationDetents([.medium, .large]) }
    .studyImport($importing)
  }
  func stat(_ title: String, _ value: Int, _ icon: String, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Image(systemName: icon).font(.body.weight(.semibold)).frame(height: 22).foregroundStyle(
        Color.sea)
      Text(String(value)).font(.book(.title)).lineLimit(1).minimumScaleFactor(0.64)
      Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.72)
    }.padding(.vertical, 14).padding(.horizontal, 12).frame(
      maxWidth: .infinity, alignment: .leading
    ).foregroundStyle(Color.ink).background(color, in: RoundedRectangle(cornerRadius: 18))
      .accessibilityElement(children: .combine)
  }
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
    case "": return tr("My interests", "我的兴趣")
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
