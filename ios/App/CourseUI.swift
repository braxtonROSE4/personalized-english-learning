import SwiftUI

extension SessionPlan {
  var photoContext: String {
    [packet?.title, packet?.read.text, action].compactMap { $0 }.joined(separator: " ")
  }
}

extension PhotoPlate {
  init(lesson: SessionPlan?, plan: Outline, softened: Bool = false) {
    self.init(
      topic: lesson?.recipe?.topic ?? plan.interest, context: lesson?.photoContext ?? plan.goal,
      softened: softened, photoSubject: lesson?.packet?.photoSubject)
  }
}

struct CourseLink: View {
  @EnvironmentObject var s: Store
  var input = ""
  var body: some View {
    NavigationLink {
      CourseHub(seed: input)
    } label: {
      let c = s.course
      let n = c?.queue.filter { !$0.paused && $0.day <= s.today }.count ?? 0
      HStack(spacing: 14) {
        if let c {
          PhotoPlate(lesson: c.current, plan: c.plan)
            .frame(width: 64, height: 72).clipShape(RoundedRectangle(cornerRadius: 13))
        } else {
          Image(systemName: "calendar.badge.plus").font(.title3).foregroundStyle(Color.sea)
            .frame(width: 44, height: 44).background(
              Color.foam, in: RoundedRectangle(cornerRadius: 13)
            )
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 4) {
          Text(
            c == nil
              ? tr("Ask Ink to plan", "请 Ink 帮我排课")
              : tr("My course", "我的课程") + (n > 0 ? tr(" · \(n) recalls", " · \(n) 条复测") : "")
          ).font(.headline)
          Text(
            !s.coachBusy.isEmpty
              ? s.coachBusy
              : c?.pending != nil
                ? tr("Resume your answer", "继续处理上次提交")
                : c?.current?.packet?.title ?? c?.current.map { $0.day + " · " + $0.task }
                  ?? (c == nil
                    ? tr("Set a goal and get a guided lesson", "说出目标，开始专属课程")
                    : tr("Course complete · View results", "已结课，查看学习记录"))
          ).font(.subheadline).lineLimit(2)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.subheadline.bold())
      }.multilineTextAlignment(.leading).foregroundStyle(Color.ink)
        .padding(c == nil ? 14 : 11).background(Color.sheet, in: RoundedRectangle(cornerRadius: 19))
    }.buttonStyle(.plain).accessibilityIdentifier("course")
  }
}
struct CoachStatus: View {
  @EnvironmentObject var s: Store
  var body: some View {
    if !s.coachBusy.isEmpty {
      HStack {
        ProgressView()
        Text(s.coachBusy)
        Spacer()
        Button(tr("Stop", "停止")) { s.cancelCoach() }.frame(minHeight: 44)
      }.panel(.mist)
    } else if !s.coachError.isEmpty {
      HStack {
        Text(s.coachError)
        Spacer()
        Button(tr("Dismiss", "关闭")) { s.coachError = "" }.frame(minHeight: 44)
      }.panel(.butter)
    }
  }
}
struct CourseHub: View {
  @EnvironmentObject var s: Store
  @State private var input: String
  @State private var creating = false
  @State private var settings = false
  @State private var topic = ""
  @State private var minutes = 0
  @State private var days: [Int] = []
  @State private var loadedProfile = false
  @FocusState var focused: Bool
  private var request: String {
    var fields = [input.clean]
    if !topic.isEmpty { fields.append("Preferred topics: " + topic) }
    if minutes > 0 { fields.append("Minutes per lesson: " + String(minutes)) }
    if !days.isEmpty {
      let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
      fields.append("Study days: " + days.sorted().map { names[$0 - 1] }.joined(separator: ", "))
    }
    return fields.joined(separator: "\n")
  }
  init(seed: String = "", requested: Bool = false) {
    _input = State(initialValue: seed)
    _creating = State(initialValue: requested)
  }
  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 13) {
          CoachStatus()
          if let proposal = s.proposal {
            // SwiftUI can still read the outgoing editor during the transition to a saved course.
            let draft = Binding(
              get: { s.proposal ?? proposal }, set: { if s.proposal != nil { s.proposal = $0 } })
            OutlineEditor(plan: draft, creating: $creating, lessons: $s.proposedDates) {
              proxy.scrollTo("course-top", anchor: .top)
            }
          } else if s.course == nil || creating {
            InkMark(size: 56)
            Text(tr("What would you like to say in English?", "你希望用英语做什么？")).font(InkUI.read(34))
              .tracking(-0.8)
            TextField(
              tr("Describe a situation and who you’ll speak to…", "说说场景和沟通对象…"), text: $input,
              axis: .vertical
            )
            .lineLimit(3...10).focused($focused).padding(16).background(
              InkPaper(color: InkUI.blue, radius: 20)
            ).accessibilityIdentifier("brief").disabled(
              s.coachJob != nil)
            Button {
              input = tr(
                "For two weeks, help me introduce my product to developers. Every day, 20 minutes. I like racing.",
                "帮我练两周，学会向开发者介绍产品。我每天有 20 分钟，喜欢赛车。")
            } label: {
              Label(tr("Try a product demo", "试试产品演示"), systemImage: "plus.circle").frame(
                minHeight: 44)
            }.accessibilityIdentifier("sample-goal").disabled(s.coachJob != nil)
            Group {
              SectionTitle(tr("Focus on", "感兴趣的话题"))
              StudyInterestGrid(value: $topic)
              SectionTitle(tr("Time per lesson", "每节课时长"))
                .onAppear {
                  guard !loadedProfile else { return }
                  loadedProfile = true
                  let profile = s.data.plan.profile
                  if let regular = profile.minutes {
                    minutes = regular
                    days = profile.weekdays.sorted()
                  }
                }
              Picker(tr("Time per lesson", "每节课时长"), selection: $minutes) {
                Text(tr("Auto", "自动")).tag(0)
                ForEach(Set([5, 10, 15, 20, 30, s.data.plan.profile.minutes ?? 30]).sorted(), id: \.self) { n in Text(tr("\(n)m", "\(n)分")).tag(n) }
              }.pickerStyle(.segmented)
              SectionTitle(tr("Practice days", "每周学习日"))
              LessonDays(days: $days)
            }.disabled(s.coachJob != nil)
            if request.count > 1500 {
              Text(
                tr(
                  "Shorten your request to 1,500 characters, including preferences.",
                  "请将需求和偏好合计缩短到 1500 字符以内。")
              ).font(.footnote).foregroundStyle(.red)
            }
            Button(tr("Preview my plan", "预览学习计划")) {
              focused = false
              s.proposeCourse(request, topic: topic, minutes: minutes, days: days)
            }.buttonStyle(Primary()).disabled(
              input.clean.isEmpty || request.count > 1500 || s.coachJob != nil
            ).accessibilityIdentifier("make-course")
            Text(
              tr(
                "DeepSeek receives your request, selections, level and any enabled profile details. Up to two paid requests per step. You’ll review the plan first.",
                "DeepSeek 接收需求、所选偏好、当前等级和已授权的补充资料，本步最多调用 2 次付费 API。生成后请先核对大纲。")
            ).font(.footnote)
            Button(tr("DeepSeek settings", "设置 DeepSeek")) { settings = true }.frame(minHeight: 44)
            if creating {
              Button(tr("Keep current course", "保留当前课程")) { creating = false }.disabled(
                s.coachJob != nil)
            }
          } else if let c = s.course {
            CourseOverview(c: c)
            Button(tr("Plan a new course", "规划新课程")) {
              creating = true
              s.coachError = ""
            }.disabled(c.pending != nil || s.coachJob != nil).frame(minHeight: 44)
          }
        }.padding(20).id("course-top")
      }
    }.id(s.proposal != nil ? 1 : s.course != nil && !creating ? 2 : 0).scrollDismissesKeyboard(
      .interactively
    ).canvas().navigationTitle(
      s.proposal != nil
        ? tr("Learning plan", "学习计划")
        : s.course == nil || creating ? tr("New plan", "新计划") : tr("Study plan", "课程安排")
    ).navigationBarTitleDisplayMode(.inline)
      .sheet(isPresented: $settings) { Settings() }
      .onAppear { s.wakeCourse() }
      .toolbar {
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button(tr("Done", "完成")) { focused = false }
        }
      }
      .modifier(ErrorPresenter()).toolbar(.hidden, for: .tabBar)
  }
}
struct OutlineEditor: View {
  @EnvironmentObject var s: Store
  @Binding var plan: Outline
  @Binding var creating: Bool
  @Binding var lessons: [SessionPlan]
  let returnToTop: () -> Void
  private var show: Bool { !lessons.isEmpty }
  @State var consent = false

  var body: some View {
    if !show {
      CourseCover(
        photo: PhotoPlate(lesson: nil, plan: plan, softened: true),
        title: plan.interest.clean.isEmpty || plan.interest.count > 65
          ? tr("\(plan.units.count) weeks of practice", "\(plan.units.count) 周学习计划")
          : plan.interest,
        caption: tr("Your outline", "你的课程大纲") + "   ·   "
          + tr("\(plan.minutes) min", "\(plan.minutes) 分钟"))
      VStack(alignment: .leading, spacing: 12) {
        field(tr("Goal", "目标"), $plan.goal)
        field(tr("Audience", "沟通对象"), $plan.audience)
        field(tr("Success looks like", "达成条件"), $plan.success)
        field(tr("Interests", "兴趣"), $plan.interest)
        field(tr("Expression to practise", "指定表达"), $plan.focus)
        Picker(tr("Level", "水平"), selection: $plan.level) {
          ForEach(["A1", "A2", "B1", "B2", "C1", "C2"], id: \.self) { Text($0) }
        }.pickerStyle(.segmented)
      }.panel()
      VStack(alignment: .leading, spacing: 8) {
        Stepper(
          tr("\(plan.minutes) min per lesson", "每课 \(plan.minutes) 分钟"), value: $plan.minutes,
          in: 5...60, step: 1)
        LessonDays(days: $plan.weekdays)
      }.padding(18).background(InkSlip(color: InkUI.blue))
      ForEach(plan.units.indices, id: \.self) { i in
        let unit = plan.units[i]
        field(
          tr("Week \(i+1)", "第 \(i+1) 周"),
          Binding(
            get: { plan.units.indices.contains(i) ? plan.units[i] : unit },
            set: { if plan.units.indices.contains(i) { plan.units[i] = $0 } }
          )
        ).panel()
      }
      Stepper(
        tr("\(plan.units.count) weeks", "\(plan.units.count) 周"),
        onIncrement: plan.units.count < 8 ? { plan.units.append(plan.goal) } : nil,
        onDecrement: plan.units.count > 1 ? { _ = plan.units.popLast() } : nil)
      Button(tr("Preview dates", "预览日程")) {
        lessons = plan.calendar(from: s.today)
        returnToTop()
      }.buttonStyle(Primary()).disabled(!plan.valid).accessibilityIdentifier("dates")
      Button(tr("Edit my request", "修改需求")) {
        creating = true
        s.proposal = nil
      }.frame(minHeight: 44)
    } else {
      LessonCalendar(lessons: lessons, day: lessons.first?.day ?? s.today)
      CourseCover(
        photo: PhotoPlate(lesson: nil, plan: plan, softened: true),
        title: tr("\(lessons.count) lessons", "\(lessons.count) 节课"),
        caption: tr(
          "\(plan.units.count) weeks   ·   \(plan.minutes) min",
          "\(plan.units.count) 周   ·   每次 \(plan.minutes) 分钟"))
      Text(plan.goal).font(.book(.title2))
      Button(tr("Edit outline", "调整大纲")) {
        lessons = []
        consent = false
        returnToTop()
      }.frame(minHeight: 44)
      Text(
        tr(
          "When you open the app, DeepSeek prepares due lessons using this plan, chosen topics, recent course titles and weak skills. Confirmed answers and task context are sent for feedback. Up to two paid requests per step. No voice files or other chats.",
          "打开应用后，DeepSeek 会按计划、选定话题、近期课名和薄弱能力准备到期课程。确认的回答和本题上下文用于反馈。每步最多调用 2 次付费 API，不发送录音或其他对话。")
      ).font(.subheadline)
      if s.course != nil {
        Text(tr("Replaces unfinished lessons. Evidence and recalls stay.", "将替换未完成的安排，学习记录和复测保留。"))
          .panel(.butter)
      } else if s.canImport {
        Text(
          tr(
            "Import Mac progress before accepting. Import closes when you start.",
            "如需导入 Mac 进度请先导入，确认后将关闭导入。")
        ).font(.footnote)
      }
      Button {
        consent.toggle()
      } label: {
        Label(
          tr("Allow course requests", "允许课程请求"),
          systemImage: consent ? "checkmark.circle.fill" : "circle"
        ).frame(minHeight: 44)
      }.accessibilityIdentifier("consent")
      Button(tr("Start this course", "开始这门课")) {
        s.accept(plan, lessons)
        if s.proposal == nil { creating = false }
      }.buttonStyle(Primary()).disabled(
        !consent || lessons.isEmpty || (lessons.first?.day ?? "") < s.today
          || lessons.contains { $0.action.clean.isEmpty || $0.action.count > 250 }
      ).accessibilityIdentifier("accept-course")
      if (lessons.first?.day ?? "") < s.today {
        Text(tr("The date changed. Edit the outline to refresh.", "日期已变化，返回大纲重新排期。"))
      }
      ForEach(lessons) { l in
        if let i = lessons.firstIndex(where: { $0.id == l.id }) {
          VStack(alignment: .leading) {
            Text(l.day + " · " + l.task).font(.headline)
            TextField(
              tr("Task", "任务"),
              text: Binding(
                get: { l.action },
                set: { v in
                  if let j = lessons.firstIndex(where: { $0.id == l.id }) { lessons[j].action = v }
                }), axis: .vertical)
            HStack {
              Button(tr("Move up", "提前")) {
                lessons[i].action = lessons[i - 1].action
                lessons[i - 1].action = l.action
              }.disabled(i == 0)
              Spacer()
              Button(tr("Remove", "删除")) {
                lessons.remove(at: i)
                for j in lessons.indices {
                  lessons[j].check =
                    j == lessons.count - 1 || lessons[j].week != lessons[j + 1].week
                }
              }.disabled(lessons.count == 1)
            }.frame(minHeight: 44)
          }.panel()
        }
      }
    }
  }
  func field(_ name: String, _ text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(name).font(.caption.bold()).foregroundStyle(Color.sea)
      TextField(name, text: text, axis: .vertical).frame(minHeight: 44)
      Divider()
    }
  }
}

struct CourseOverview: View {
  @EnvironmentObject var s: Store
  let c: Course
  @State var preference = false
  @State var more = false
  @State var clock = Date()
  var body: some View {
    let budget = c.budget(s.today, s.due.count, clock)
    let lesson = c.current
    let active = lesson?.day == s.today
    if let next = lesson, next.day > s.today, let weak = c.weakness(next.day), next.step == 0 {
      AdaptationCard(course: c, evidence: weak, next: next)
    }
    LessonCalendar(lessons: c.sessions, day: s.today)
    CourseCover(
      photo: PhotoPlate(lesson: lesson, plan: c.plan, softened: true),
      title: lesson?.packet?.title
        ?? (lesson == nil || c.plan.interest.clean.isEmpty ? c.plan.goal : c.plan.interest),
      caption: (active ? tr("Today", "今天") : (lesson?.day ?? tr("Complete", "已结课"))) + "   ·   "
        + tr(
          "\(active ? budget.minutes : c.plan.minutes) min",
          "\(active ? budget.minutes : c.plan.minutes) 分钟"))
    VStack(alignment: .leading, spacing: 8) {
      if let lesson, lesson.packet == nil { Text(lesson.action).font(.book(.title3)) }
      Text(c.plan.success).font(.callout)
      let finished = c.sessions.filter { $0.finished != nil }.count
      ProgressView(value: Double(finished), total: Double(max(1, c.sessions.count))).tint(Color.sea)
      Text(
        tr("\(finished) of \(c.sessions.count) lessons", "已完成 \(finished) / \(c.sessions.count) 课")
      )
      .font(.footnote).foregroundStyle(.secondary)
    }
    if c.pending != nil { PendingAnswer() }
    if let r = c.queue.filter({ !$0.paused }).sorted(by: {
      max(Day.date($0.day) ?? clock, $0.earliest) < max(Day.date($1.day) ?? clock, $1.earliest)
    }).first {
      if r.available(s.today, clock) && c.pending == nil {
        NavigationLink {
          RevisitPage(id: r.id)
        } label: {
          Line(
            icon: "arrow.counterclockwise", title: tr("Recall in a new situation", "换个场景再说一次"),
            detail: tr(
              "\(c.due(s.today,clock).count) due · Try without a hint",
              "到期 \(c.due(s.today,clock).count) 条，先试试独立作答")
          ).panel(.apricot)
        }.accessibilityIdentifier("recall").disabled(s.coachJob != nil)
        Button(tr("Pause this recall", "暂停这条复测")) {
          s.adjust { course in
            if let i = course.queue.firstIndex(where: { $0.id == r.id }) {
              course.queue[i].paused = true
            }
          }
          s.wakeCourse()
        }.frame(minHeight: 44).disabled(s.coachJob != nil)
      } else {
        Text(
          tr("Next recall · ", "下次复测 · ")
            + max(Day.date(r.day) ?? clock, r.earliest).formatted(
              date: .abbreviated, time: .shortened)
        ).font(.subheadline).panel(.apricot)
      }
    }
    if c.queue.contains(where: { $0.paused }) {
      Button(tr("Resume paused recalls", "恢复暂停的复测")) {
        s.adjust { course in for i in course.queue.indices { course.queue[i].paused = false } }
      }.frame(minHeight: 44).disabled(s.coachJob != nil)
    }
    if let lesson, active, c.pending == nil {
      let extra = budget.extra
      if let p = lesson.packet {
        NavigationLink {
          LessonPage(id: lesson.id)
        } label: {
          HStack {
            Text(lesson.step == 0 ? tr("Start lesson", "开始学习") : tr("Continue lesson", "继续学习"))
            Spacer()
            Image(systemName: "arrow.right")
          }
        }.buttonStyle(Primary()).accessibilityIdentifier("open-lesson").disabled(s.coachJob != nil)
        if c.due(s.today, clock).isEmpty {
          Text(p.terms.map(\.english).joined(separator: "  ·  ")).foregroundStyle(Color.sea).font(
            .subheadline.bold())
        }
      } else if s.coachJob == nil {
        Button(
          extra > 0
            ? tr("Study today · +\(extra) min", "今天继续学，多用 \(extra) 分钟")
            : tr("Prepare lesson", "准备本课")
        ) {
          s.adjust { $0.extraDay = s.today }
          s.wakeCourse(manual: true)
        }.buttonStyle(Primary()).accessibilityIdentifier("prepare")
      }
      if let recipe = lesson.recipe, !recipe.support.isEmpty {
        Label(
          tr(
            "Two recent misses · \(recipe.support). One expression today, with shorter examples.",
            "最近两次未达标，今天用短句集中练习一个表达。"), systemImage: "scope"
        ).font(.subheadline).panel(.lilac)
      }
    }
    VStack(alignment: .leading, spacing: 10) {
      Text(tr("Time plan", "时间分配")).font(.book(.title3))
      if active {
        HStack(spacing: 8) {
          ForEach(
            Array(["textformat.abc", "headphones", "book", "mic.fill"].enumerated()), id: \.offset
          ) { i, icon in
            let done = (lesson?.step ?? 0) > i && (i < 3 || lesson?.finished != nil)
            Image(systemName: done ? "checkmark" : icon).font(.headline).foregroundStyle(Color.ink)
              .frame(maxWidth: .infinity, minHeight: 44).background(
                [Color.apricot, .mist, .lilac, .butter][i], in: RoundedRectangle(cornerRadius: 13)
              )
              .accessibilityLabel(
                [tr("Expressions", "表达"), tr("Listen", "听力"), tr("Read", "阅读"), tr("Speak", "口语")][
                  i])
          }
        }
      }
      Text(
        tr(
          "\(budget.lesson) min lesson · \(budget.reviews) recalls · \(budget.cards) word cards",
          "课程 \(budget.lesson) 分钟 · 复测 \(budget.reviews) 条 · 词卡 \(budget.cards) 张"))
      let later =
        max(0, s.due.count - budget.cards) + max(0, c.due(s.today, clock).count - budget.reviews)
      if later > 0 {
        Text(tr("\(later) deferred · due dates unchanged", "暂缓 \(later) 条，原到期日不变")).foregroundStyle(
          .secondary)
      }
      if budget.cards > 0 {
        Button(tr("Review \(budget.cards) cards", "先复习 \(budget.cards) 张词卡")) {
          s.startRound(Array(s.due.prefix(budget.cards)))
        }.frame(minHeight: 44)
      }
      Divider()
      Button {
        preference = true
      } label: {
        Label(tr("Time & interests", "时间和偏好"), systemImage: "slider.horizontal.3")
      }.frame(minHeight: 44).disabled(s.coachJob != nil).accessibilityIdentifier("timing")
      if lesson != nil && c.pending == nil {
        Button(tr("Move to next study day", "顺延至下个学习日")) {
          s.adjust { $0.schedule(s.today, skip: true) }
        }.frame(minHeight: 44).disabled(s.coachJob != nil)
      }
    }.font(.subheadline).panel()
    NavigationLink {
      CourseReport()
    } label: {
      Line(
        icon: "chart.xyaxis.line", title: tr("Seven-day report", "近七天报告"),
        detail: tr("Answers, practice modes and adjustments", "查看表现、作答方式与调整依据")
      ).panel(.lilac)
    }.accessibilityIdentifier("course-report")
    DisclosureGroup(tr("Schedule & previous lessons", "日程和往期课程"), isExpanded: $more) {
      ForEach(c.sessions + c.past.reversed()) { l in
        VStack(alignment: .leading, spacing: 6) {
          Text(l.day + " · " + l.task).font(.subheadline)
          if l.id != c.current?.id, let packet = l.packet {
            NavigationLink {
              LessonArchive(p: packet, photo: PhotoPlate(lesson: l, plan: c.plan))
            } label: {
              Label(packet.title, systemImage: l.finished != nil ? "checkmark.circle" : "book")
                .frame(minHeight: 44)
            }
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
      }
    }.panel()
      .sheet(isPresented: $preference) { CoursePreferences(c: c) }
      .task {
        while !Task.isCancelled {
          clock = Date()
          try? await Task.sleep(for: .seconds(15))
        }
      }
  }
}
struct CoursePreferences: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let c: Course
  @State var minutes = 30
  @State var topic = ""
  @State var interest = ""
  @State var focus = ""
  @State var auto = true
  @State var refresh = false
  var body: some View {
    NavigationStack {
      Form {
        Section {
          HStack {
            VStack(alignment: .leading, spacing: 8) {
              Text(tr("Usual plan", "常规计划")).font(.subheadline).foregroundStyle(Color.sea)
              Text(tr("\(c.plan.minutes) min", "\(c.plan.minutes) 分钟")).font(.book(.title2))
            }
            Spacer()
            Image(systemName: "arrow.right")
            Spacer()
            VStack(alignment: .leading, spacing: 8) {
              Text(tr("Today", "今天")).font(.subheadline).foregroundStyle(Color.sea)
              Text(tr("\(minutes) min", "\(minutes) 分钟")).font(.book(.title2))
            }
          }.padding(.vertical, 9)
        }.listRowBackground(Color.mist)
        Section(tr("Today only", "仅今天")) {
          let allocation = TimeBudget(
            minutes, s.due.count, c.due(s.today).count, c.current?.day == s.today ? c.current : nil)
          Stepper(tr("\(minutes) min", "\(minutes) 分钟"), value: $minutes, in: 5...60)
          Text(
            tr(
              "\(allocation.lesson) min lesson · \(allocation.reviews) recalls · \(allocation.cards) word cards",
              "课程 \(allocation.lesson) 分钟 · 复测 \(allocation.reviews) 条 · 词卡 \(allocation.cards) 张")
          )
          .font(.subheadline).foregroundStyle(.secondary)
          if allocation.extra > 0 {
            Text(
              tr(
                "Starting this lesson may take \(allocation.extra) extra minutes.",
                "开始本课可能需要额外 \(allocation.extra) 分钟。")
            ).font(.footnote)
          }
          TextField(tr("Today’s topic", "临时主题"), text: $topic)
          if c.current?.step == 0, c.current?.packet != nil, c.current?.day == s.today {
            Toggle(
              tr("Replace unstarted lesson · API rates apply", "重新准备未开始的课，按 API 计费"), isOn: $refresh
            )
          }
        }
        Section(tr("Future lessons", "以后备课")) {
          TextField(tr("Interests", "偏好"), text: $interest)
          TextField(tr("Target expression", "指定表达"), text: $focus)
          let words = s.data.saved.compactMap { s.index[$0] }.filter {
            $0.isTerm && $0.title.count <= 60
          }.sorted { $0.title < $1.title }
          if !words.isEmpty {
            Menu(tr("From saved words", "从收藏词中选择")) {
              ForEach(words) { w in Button(w.title) { focus = w.title } }
            }
          }
          Toggle(tr("Prepare automatically", "自动备课"), isOn: $auto)
          Text(
            tr(
              "DeepSeek uses these choices when preparing lessons. Started lessons stay unchanged.",
              "备课时 DeepSeek 会使用这些偏好。已开始的内容保持不变。")
          ).font(.footnote)
        }
        Button(tr("Save changes", "保存修改")) {
          guard c == s.course else {
            dismiss()
            return
          }
          s.adjust { v in
            v.specialDay = s.today
            v.minutes = minutes
            v.topic = topic
            v.plan.interest = interest
            v.plan.focus = focus
            v.auto = auto

          }
          dismiss()
          s.wakeCourse(manual: refresh, replace: refresh)
        }.disabled(
          topic.count > 300 || interest.count > 300 || focus.count > 60 || s.coachJob != nil
        ).accessibilityIdentifier("save-time")
      }.scrollContentBackground(.hidden).background(Color.paper)
        .navigationTitle(tr("Preferences", "课程偏好")).navigationBarTitleDisplayMode(.inline).toolbar {
          Close()
        }
        .onAppear {
          minutes = c.budget(s.today, s.due.count).minutes
          topic = c.specialDay == s.today ? c.topic : ""
          interest = c.plan.interest
          focus = c.plan.focus
          auto = c.auto
        }
    }
  }
}

struct LessonDays: View {
  @Binding var days: [Int]
  @Environment(\.dynamicTypeSize) var size
  var body: some View {
    let columns = size.isAccessibilitySize ? 3 : 7
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 6
    ) {
      ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
        let on = days.contains(d)
        Button {
          if on { days.removeAll { $0 == d } } else { days.append(d) }
        } label: {
          Text(
            tr(
              ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"][d - 1],
              ["日", "一", "二", "三", "四", "五", "六"][d - 1])
          )
          .font(.subheadline.weight(.medium)).minimumScaleFactor(0.8)
          .foregroundStyle(on ? Color.sheet : .ink)
          .frame(maxWidth: .infinity, minHeight: 44)
          .background(on ? Color.sea : Color.sheet, in: Circle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
      }
    }
  }
}

struct LessonCalendar: View {
  let lessons: [SessionPlan], day: String
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var size
  @State private var offset = 0
  private func date(_ day: String) -> Date { Day.date(day) ?? Date() }
  var body: some View {
    let first = Day.add(
      day, -((Day.calendar.component(.weekday, from: date(day)) + 5) % 7) + offset * 7)
    let end = Day.add(first, 6)
    let marker = first <= day && day <= end ? day : first
    VStack(spacing: 8) {
      HStack {
        Text(date(marker).formatted(.dateTime.month(.wide).year().locale(locale)))
          .font(.editorial(26, relativeTo: .title2))
        Spacer()
        Button {
          offset -= 1
        } label: {
          Image(systemName: "chevron.left").frame(width: 44, height: 44)
        }
        .disabled(min(lessons.first?.day ?? day, day) >= first)
        .accessibilityLabel(tr("Previous week", "上一周"))
        Button {
          offset += 1
        } label: {
          Image(systemName: "chevron.right").frame(width: 44, height: 44)
        }
        .disabled(max(lessons.last?.day ?? day, day) <= end)
        .accessibilityLabel(tr("Next week", "下一周"))
      }
      LazyVGrid(
        columns: Array(
          repeating: GridItem(.flexible(), spacing: 4), count: size.isAccessibilitySize ? 3 : 7),
        spacing: 6
      ) {
        ForEach(0..<7, id: \.self) { i in
          let key = Day.add(first, i)
          let lesson = lessons.first { $0.day == key }
          VStack(spacing: 6) {
            Text(date(key).formatted(.dateTime.weekday(.narrow).locale(locale)))
              .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(String(Day.calendar.component(.day, from: date(key))))
              .font(.subheadline.weight(.medium))
              .foregroundStyle(day == key ? Color.sheet : .ink)
              .frame(maxWidth: .infinity, minHeight: 34)
              .background(
                day == key ? Color.sea : lesson == nil ? Color.paper : Color.mist, in: Circle())
          }.accessibilityElement(children: .ignore)
            .accessibilityLabel(key + " " + (lesson?.task ?? tr("No lesson", "未排课")))
        }
      }.padding(12).background(Color.sheet, in: RoundedRectangle(cornerRadius: 18))
      if offset != 0 {
        ForEach(lessons.filter { $0.day >= first && $0.day <= end }) { lesson in
          HStack(alignment: .firstTextBaseline) {
            Text(lesson.day.suffix(5)).foregroundStyle(Color.sea).monospacedDigit()
            Text(lesson.task)
            Spacer()
          }.font(.subheadline)
        }
      }
    }
  }
}

struct CourseCover: View {
  let photo: PhotoPlate, title: String, caption: String
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(caption).font(.subheadline.weight(.semibold)).foregroundStyle(Color.sea)
      Text(title).font(.editorial(title.count > 30 ? 25 : 32, relativeTo: .title))
        .tracking(-0.45).fixedSize(horizontal: false, vertical: true)
    }.padding(.trailing, type.isAccessibilitySize ? 0 : 99)
      .frame(maxWidth: .infinity, minHeight: 124, alignment: .leading).padding(18)
      .background {
        photo
          .overlay(type.isAccessibilitySize ? Color.mist.opacity(0.87) : Color.clear)
      }
      .foregroundStyle(Color.ink)
      .clipShape(RoundedRectangle(cornerRadius: 22))
  }
}

struct AdaptationCard: View {
  @EnvironmentObject var s: Store
  let course: Course
  let evidence: Evidence
  let next: SessionPlan
  var body: some View {
    let prepared = next.preparedEarly == true && next.packet != nil
    VStack(alignment: .leading, spacing: 13) {
      HStack(spacing: 9) {
        AgentOrb().frame(width: 28, height: 28)
        Text(prepared ? tr("Next lesson ready", "下一课已备好") : tr("Next lesson adjusted", "下一课已调整"))
          .font(.subheadline.weight(.semibold)).foregroundStyle(Color.sea)
        Spacer()
        if let date = Day.date(next.day) {
          Text(date, format: .dateTime.month(.abbreviated).day()).font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
        }
      }
      Text(evidence.phrase).font(.editorial(32, relativeTo: .title)).tracking(-0.7).fixedSize(
        horizontal: false, vertical: true)
      Text(
        tr(
          "Two \(evidence.mode.label.lowercased()) answers needed another try. We’ll practise this expression in a new situation with shorter examples.",
          "近七天两次\(evidence.mode.label)作答需要重练。下一课会换一个场景，用短句集中练这个表达。")
      )
      .lineSpacing(3).font(.subheadline)
      if let previous = course.lesson(evidence.lesson)?.recipe, previous.count > 1 {
        HStack(spacing: 12) {
          Text(tr("\(previous.count) expressions", "\(previous.count) 个表达")).foregroundStyle(
            .secondary)
          Image(systemName: "arrow.right").font(.footnote)
          Text(tr("1 expression", "1 个表达")).bold()
        }.font(.subheadline).foregroundStyle(Color.sea)
      }
      if prepared, let packet = next.packet {
        Divider()
        Text(packet.title).font(.book(.title3))
        Label(
          tr(
            "A new listening exercise and a reading, followed by a question for you.",
            "先听一段新材料，读一篇短文，再试着自己回答。"), systemImage: "waveform"
        ).font(.subheadline).lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
      } else if next.packet == nil {
        Button {
          s.wakeCourse(manual: true, prepareNext: true)
        } label: {
          HStack {
            Text(tr("Prepare next lesson", "提前备课"))
            Spacer()
            Image(systemName: "arrow.right")
          }
        }.buttonStyle(Primary(light: true)).disabled(s.coachJob != nil).accessibilityIdentifier(
          "prepare-next")
        Text(tr("Uses DeepSeek. Your study dates stay the same.", "使用 DeepSeek，不改变课程日期。")).font(
          .caption
        ).foregroundStyle(.secondary)
      }
    }.foregroundStyle(Color.ink).panel(.mist).accessibilityElement(children: .contain)
  }
}
