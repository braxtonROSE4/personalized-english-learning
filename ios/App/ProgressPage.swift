import SwiftUI

struct WelcomePanel: View {
  private var goals: [(String, String)] {
    [
      ("F1", tr("Explain a pit stop to a new fan.", "给刚看赛车的朋友讲解进站。")),
      ("Startups", tr("Pitch my startup in one minute.", "用一分钟介绍我的创业项目。")),
      ("Product design", tr("Explain a design decision.", "说清一次产品设计取舍。")),
    ]
  }
  var body: some View {
    VStack(spacing: 16) {
      InkMark(size: 80, mood: "happy")
      Text(tr("What would you like to say in English?", "你想用英语说些什么？"))
        .font(InkUI.read(34)).tracking(-0.8).multilineTextAlignment(.center)
      Text(tr("Pick a goal to plan a course with Ink.", "选一个目标，让 Ink 帮你安排课程。"))
        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
      VStack(spacing: 0) {
        ForEach(goals.indices, id: \.self) { i in
          let goal = goals[i]
          if i > 0 { Divider() }
          NavigationLink {
            CourseHub(seed: goal.1)
          } label: {
            HStack(spacing: 14) {
              PhotoPlate(topic: goal.0, context: goal.1)
                .frame(width: 62, height: 53).clipShape(RoundedRectangle(cornerRadius: 17))
                .rotationEffect(.degrees(i == 1 ? 3 : -3))
              Text(goal.1).font(.callout).multilineTextAlignment(.leading)
              Spacer(minLength: 0)
              Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 11).contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }
    }.foregroundStyle(Color.ink).padding(.top, 10)
  }
}
struct ProgressPage: View {
  @EnvironmentObject var s: Store
  @Environment(\.dynamicTypeSize) var type
  @State var settings = false
  @State var history = false
  var body: some View {
    let stats = Activity(s.data, today: s.today)
    let goal = max(1, s.data.plan.total)
    let ratio = min(1, Double(s.first.count) / Double(goal))
    LearningScroll {
      HStack(spacing: 8) {
        SubpageBack()
        PageHeader(LearningPage.progress.title, "") {
        Button {
          settings = true
        } label: {
          Image(systemName: "person").headerIcon()
        }
        .accessibilityIdentifier("profile").accessibilityLabel(tr("Profile", "个人资料"))
        }
      }
    } content: {
      VStack(alignment: .leading, spacing: 21) {
        WeekActivity(stats: stats, today: s.today)
        let layout =
          type.isAccessibilitySize
          ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
          stat(tr("Day streak", "连续天数"), stats.streak)
          stat(tr("Words studied", "已学词汇"), s.first.count)
          stat(tr("Phrases", "表达句型"), stats.phrases)
        }
        Divider()
        VStack(spacing: 13) {
          HStack {
            Text(tr("Your goal", "词汇目标")).font(.title3.weight(.semibold))
            Spacer()
            Button {
              settings = true
            } label: {
              Label(tr("Edit goal", "编辑目标"), systemImage: "pencil").labelStyle(.titleAndIcon).font(
                .subheadline.weight(.medium)
              ).frame(minHeight: 44)
            }.accessibilityIdentifier("edit-goal")
          }
          HStack {
            Text(tr("\(s.first.count) of \(goal) words", "\(s.first.count) / \(goal) 个词"))
            Spacer()
            Text(ratio.formatted(.percent.precision(.fractionLength(0)))).foregroundStyle(
              .secondary)
          }.font(.subheadline)
          Capsule().fill(Color.ink.opacity(0.08)).frame(height: 8).overlay(alignment: .leading) {
            GeometryReader { g in
              Capsule().fill(Color.adaptive(0x76afd8, 0x9cd2fc)).frame(width: g.size.width * ratio)
            }
          }
        }
        Divider()
        HStack {
          Text(tr("Next review", "下一次复习")).font(.title3.weight(.semibold))
          Spacer()
          NavigationLink {
            CourseHub()
          } label: {
            Text(tr("Study plan", "学习计划")).font(.subheadline.weight(.medium)).frame(minHeight: 44)
          }.accessibilityIdentifier("course")
        }
        if let due = s.due.first {
          Button {
            s.startRound(s.due)
          } label: {
            Line(
              icon: "arrow.clockwise", title: due.item.title,
              detail: tr("\(s.due.count) due today", "今日复习 \(s.due.count) 题"))
          }.buttonStyle(.plain)
        } else if let record = s.data.memory.values.min(by: { $0.due < $1.due }),
          let item = s.index[record.item]
        {
          NavigationLink {
            MaterialView(item: item)
          } label: {
            Line(icon: "book", title: item.title, detail: record.due)
          }.buttonStyle(.plain)
        } else {
          Button {
            s.showProgress = false
          } label: {
            Line(
              icon: "book", title: tr("Study a word", "学习一个单词"),
              detail: tr("Your first review will appear here.", "完成自评后，这里会显示复习时间。"))
          }.buttonStyle(.plain)
        }
        Button {
          s.openPageAgent()
        } label: {
          Line(
            icon: "calendar", title: tr("Adjust my plan", "调整计划"),
            detail: tr("Review your week with Ink", "和 Ink 一起回顾本周"))
        }.buttonStyle(.plain).accessibilityIdentifier("ask-tutor")
        Divider()
        Button {
          history = true
        } label: {
          VStack(alignment: .leading, spacing: 15) {
            HStack {
              Text(tr("Study activity", "学习记录")).font(.headline)
              Spacer()
              Image(systemName: "chevron.right").font(.footnote)
            }
            Heatmap(days: stats.days, today: s.today)
            Text(tr("15 weeks of answers", "最近 15 周答题记录")).font(.caption).foregroundStyle(
              .secondary)
          }
        }.buttonStyle(.plain).accessibilityIdentifier("history")
      }.foregroundStyle(Color.ink).padding(.horizontal, 20).padding(.vertical, 12)
    }.canvas().toolbar(.hidden, for: .navigationBar)
      .sheet(isPresented: $settings) { Settings() }
      .sheet(isPresented: $history) { History() }
  }
  func stat(_ name: String, _ n: Int) -> some View {
    VStack(spacing: 5) {
      Text(n.formatted()).font(InkUI.read(32)).lineLimit(1).minimumScaleFactor(0.66)
      Text(name).font(.footnote).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
  }
}

private struct Bloom: View {
  let index: Int, count: Int
  var body: some View {
    Canvas { ctx, size in
      let x = size.width / 2
      let y: CGFloat = count == 0 ? 32 : 15
      let stem = Color(red: 0.30, green: 0.52, blue: 0.25)
      var path = Path()
      path.move(to: CGPoint(x: x, y: 45))
      path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - 2, y: 36))
      ctx.stroke(path, with: .color(stem), lineWidth: 1.9)
      for dir in [-1.0, 1.0] {
        var leaf = Path()
        let a = CGPoint(x: x, y: 42 + (dir > 0 ? -4 : 0))
        leaf.move(to: a)
        leaf.addQuadCurve(
          to: CGPoint(x: x + dir * 12, y: a.y - 10), control: CGPoint(x: x + dir * 10, y: a.y + 1))
        leaf.addQuadCurve(to: a, control: CGPoint(x: x + dir * 3, y: a.y - 11))
        ctx.fill(leaf, with: .color(stem.opacity(count > 0 ? 0.9 : 0.48)))
      }
      if count > 0 {
        let colors: [Color] = [.purple, .orange, .white, .blue, .orange, .white, .red]
        let petals = 5 + index % 3
        for i in 0..<petals {
          var c = ctx
          c.translateBy(x: x, y: y)
          c.rotate(by: .degrees(Double(360 * i) / Double(petals) + Double(index) * 11))
          let r = CGFloat(10 + min(count, 5))
          c.fill(
            Path(ellipseIn: CGRect(x: -4.4, y: -r, width: 9, height: r)),
            with: .color(colors[index].opacity(0.85)))
        }
        ctx.fill(
          Path(ellipseIn: CGRect(x: x - 4.3, y: y - 4.3, width: 8.6, height: 8.6)),
          with: .color(.yellow))
        ctx.fill(
          Path(ellipseIn: CGRect(x: x - 1.9, y: y - 1.9, width: 3.8, height: 3.8)),
          with: .color(stem))
      }
    }.frame(height: 49)
  }
}

struct WeekActivity: View {
  let stats: Activity, today: String
  @State private var offset = 0
  @State private var pick = 6
  @Environment(\.locale) var locale
  var body: some View {
    let days = (-6...0).map { Day.add(today, $0 - offset * 7) }
    let counts = days.map { stats.days[$0, default: 0] }
    VStack(spacing: 10) {
      HStack(spacing: 0) {
        Text(stamp(days[0]) + " – " + stamp(days[6])).font(.subheadline.weight(.medium))
        Spacer()
        Button {
          offset += 1
          pick = 6
        } label: {
          Image(systemName: "chevron.left").frame(width: 44, height: 44)
        }.accessibilityLabel(tr("Previous week", "上一周"))
        Button {
          offset -= 1
          pick = 6
        } label: {
          Image(systemName: "chevron.right").frame(width: 44, height: 44)
        }.disabled(offset == 0).accessibilityLabel(tr("Next week", "下一周"))
      }
      HStack(spacing: 0) {
        ForEach(0..<7, id: \.self) { i in
          Button {
            pick = i
          } label: {
            VStack(spacing: 7) {
              Bloom(index: i, count: counts[i])
              Text(
                (Day.date(days[i]) ?? Date()).formatted(.dateTime.weekday(.narrow).locale(locale))
              )
              .font(.caption.bold()).frame(width: 23, height: 23)
              .foregroundStyle(pick == i ? Color.sheet : Color.ink)
              .background(pick == i ? Color.ink : Color.clear, in: Circle())
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel(stamp(days[i]) + ", \(counts[i])")
        }
      }
      HStack {
        Text(
          (days[pick] == today ? tr("Today", "今天") : stamp(days[pick])) + " · "
            + answers(counts[pick]))
        Spacer()
        Text(tr("\(counts.reduce(0,+)) this week", "全周 \(counts.reduce(0,+)) 次"))
      }.font(.footnote).padding(.vertical, 7)
    }.padding(.horizontal, 15).padding(.top, 5).padding(.bottom, 13).background {
      InkPaper(color: InkUI.blue, radius: 27).overlay(
        LinearGradient(
          colors: [.clear, InkUI.green.opacity(0.65)], startPoint: .top, endPoint: .bottom
        ).clipShape(RoundedRectangle(cornerRadius: 27)))
    }
  }
  func stamp(_ day: String) -> String {
    (Day.date(day) ?? Date()).formatted(.dateTime.month(.abbreviated).day().locale(locale))
  }
  func answers(_ n: Int) -> String { tr(n == 1 ? "1 answer" : "\(n) answers", "\(n) 次作答") }
}
