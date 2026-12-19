import SwiftUI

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
        Image(systemName: "graduationcap.fill").font(.title2).foregroundStyle(Color.sea).frame(
          width: 48, height: 48
        ).background(Color.sheet, in: Circle())
        VStack(alignment: .leading, spacing: 4) {
          Text(
            c == nil
              ? tr("Plan with my Agent", "让 Agent 帮我排课")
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
      }.multilineTextAlignment(.leading).foregroundStyle(Color.ink).panel(.mist)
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
  @FocusState var focused: Bool
  init(seed: String = "") { _input = State(initialValue: seed) }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        CoachStatus()
        if let draft = s.proposal {
          OutlineEditor(plan: draft, creating: $creating)
        } else if s.course == nil || creating {
          Label(tr("PERSONAL COURSE", "个人课程"), systemImage: "graduationcap.fill").font(
            .caption.bold()
          ).tracking(1.2).foregroundStyle(Color.sea)
          Text(tr("What do you want to do in English?", "你希望用英语做什么？")).font(.book(.largeTitle))
          Text(
            tr(
              "Describe a real situation, who you’re speaking to and when you can practise.",
              "说说真实场景、沟通对象和可以练习的时间。")
          ).foregroundStyle(.secondary)
          TextField(tr("I want to…", "我想…"), text: $input, axis: .vertical).lineLimit(4...10)
            .focused($focused).panel().accessibilityIdentifier("brief")
          Button {
            input = tr(
              "For two weeks, help me introduce my product to developers. Every day, 20 minutes. I like racing.",
              "帮我练两周，学会向开发者介绍产品。我每天有 20 分钟，喜欢赛车。")
          } label: {
            Label(tr("Try a product demo", "试试产品演示"), systemImage: "plus.circle").frame(
              minHeight: 44)
          }.accessibilityIdentifier("sample-goal")
          Button(tr("Plan my weeks", "生成每周大纲")) {
            focused = false
            s.proposeCourse(input.clean)
          }.buttonStyle(Primary()).disabled(
            input.clean.isEmpty || input.count > 1500 || s.coachJob != nil
          ).accessibilityIdentifier("make-course")
          Text(
            tr(
              "Sends only this request and your level to DeepSeek. Up to two paid requests per step. You’ll review the plan first.",
              "仅将这段需求和当前等级发给 DeepSeek，本步最多调用 2 次付费 API。生成后请先核对大纲。")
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
      }.padding(20)
    }.id(s.proposal != nil ? 1 : s.course != nil && !creating ? 2 : 0).scrollDismissesKeyboard(
      .interactively
    ).canvas().navigationTitle(tr("Personal Agent", "个人学习 Agent")).navigationBarTitleDisplayMode(
      .inline
    )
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
  @State var plan: Outline
  @Binding var creating: Bool
  @State var lessons = [SessionPlan]()
  @State var show = false
  @State var consent = false

  var body: some View {
    if !show {
      Text(tr("Your outline", "你的课程大纲")).font(.book(.largeTitle))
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
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 3)], spacing: 5) {
          ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
            let on = plan.weekdays.contains(d)
            Button {
              if on { plan.weekdays.removeAll { $0 == d } } else { plan.weekdays.append(d) }
            } label: {
              Text(
                tr(
                  ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"][d - 1],
                  ["日", "一", "二", "三", "四", "五", "六"][d - 1])
              ).font(.body.bold()).frame(width: 44, height: 44).foregroundStyle(
                on ? Color.navy : .ink
              ).background(on ? Color.leaf : Color.sheet, in: Circle())
            }.accessibilityAddTraits(on ? .isSelected : [])
          }
        }
      }.panel(.mist)
      ForEach(plan.units.indices, id: \.self) { i in
        field(tr("Week \(i+1)", "第 \(i+1) 周"), $plan.units[i]).panel()
      }
      Stepper(
        tr("\(plan.units.count) weeks", "\(plan.units.count) 周"),
        onIncrement: plan.units.count < 8 ? { plan.units.append(plan.goal) } : nil,
        onDecrement: plan.units.count > 1 ? { _ = plan.units.popLast() } : nil)
      Button(tr("Preview dates", "预览日程")) {
        lessons = plan.calendar(from: s.today)
        show = true
      }.buttonStyle(Primary()).disabled(!plan.valid).accessibilityIdentifier("dates")
      Button(tr("Edit my request", "修改需求")) { s.proposal = nil }.frame(minHeight: 44)
    } else {
      Text(tr("Your schedule", "你的日程")).font(.book(.largeTitle))
      Text(plan.goal).font(.headline)
      Button(tr("Edit outline", "调整大纲")) {
        show = false
        consent = false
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
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(active ? tr("TODAY", "今天") : (lesson?.day ?? tr("COMPLETE", "已结课"))).font(
          .caption.bold()
        ).tracking(1.4)
        Spacer()
        Label(tr("\(budget.minutes) min", "\(budget.minutes) 分钟"), systemImage: "clock").font(
          .subheadline.bold())
      }
      Text(lesson?.packet?.title ?? lesson?.task ?? c.plan.goal).font(.book(.title))
      Text(c.plan.success).font(.callout)
      HStack(spacing: 4) {
        ForEach(0..<min(14, c.sessions.count), id: \.self) { i in
          let n = c.sessions.filter { $0.finished != nil }.count
          let part = i * c.sessions.count / min(14, c.sessions.count)
          Capsule().fill(part < n ? Color.navy : part == n ? Color.white : .white.opacity(0.42))
            .frame(height: 6)
        }
      }.padding(.top, 4)
      Text(
        tr(
          "\(c.sessions.filter{$0.finished != nil}.count) of \(c.sessions.count) lessons",
          "已完成 \(c.sessions.filter{$0.finished != nil}.count) / \(c.sessions.count) 课")
      ).font(.footnote)
    }.foregroundStyle(Color.navy).padding(20).frame(maxWidth: .infinity, alignment: .leading)
      .background {
        GeometryReader { g in
          Image(
            uiImage: UIImage(
              contentsOfFile: Bundle.main.bundleURL.appendingPathComponent("study-sky.png").path)
              ?? UIImage()
          )
          .resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
          .overlay(
            LinearGradient(
              colors: [Color.white.opacity(0.77), Color.white.opacity(0.15)], startPoint: .leading,
              endPoint: .trailing))
        }
      }.clipShape(RoundedRectangle(cornerRadius: 25))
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
              LessonArchive(p: packet)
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
        Section(tr("Today only", "仅今天")) {
          Stepper(tr("\(minutes) min", "\(minutes) 分钟"), value: $minutes, in: 5...60)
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
      }.navigationTitle(tr("Preferences", "课程偏好")).toolbar { Close() }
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
