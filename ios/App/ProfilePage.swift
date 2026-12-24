import SwiftUI

struct ProfileSheet: View {
  @EnvironmentObject private var store: Store
  @Environment(\.dismiss) private var dismiss
  @Binding var fresh: Bool
  @Binding var practice: [TaskCard]
  @Binding var question: String
  let welcome: Bool
  @State private var revision: Int?
  @State private var draft = Plan()

  private func save() -> Bool {
    guard revision == store.data.revision else {
      store.error = tr("Your records changed. Reopen My Profile.", "学习记录已变化，请重新打开个人资料。")
      return false
    }
    guard draft.valid else {
      store.error = tr("Keep each entry within 500 characters.", "每处输入不能超过 500 字。")
      return false
    }
    guard draft == store.data.plan || store.edit({ $0.plan = draft }) else { return false }
    fresh = true
    return true
  }
  var body: some View {
    NavigationStack {
      LearningProfile(plan: $draft, welcome: welcome) { cards, prompt in
        guard save() else { return }
        practice = cards
        question = prompt
        dismiss()
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(welcome ? tr("Skip", "跳过") : tr("Cancel", "取消")) {
            fresh = true
            dismiss()
          }.accessibilityIdentifier("profile-cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(welcome ? tr("Continue", "继续") : tr("Save", "保存")) {
            if save() { dismiss() }
          }.accessibilityIdentifier("onboard-done")
        }
      }
    }.modifier(ErrorPresenter()).onAppear {
      guard revision == nil else { return }
      draft = store.data.plan
      if welcome { draft.profile.unsure = true }
      revision = store.data.revision
    }
  }
}

struct LearningProfile: View {
  @EnvironmentObject private var store: Store
  @Binding var plan: Plan
  var welcome = false
  var start: (([TaskCard], String) -> Void)? = nil
  @State private var page = 0
  @State private var report: ProfileReport?
  @State private var previous: ProfileReport?
  @State private var details = false
  @State private var correcting: EnglishSkill?
  @State private var correction = ""

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Color.clear.frame(height: 1).id("top")
          if welcome {
            Text(tr("Make English yours", "从你想用的英语开始")).font(.book(.largeTitle))
            Text(
              tr(
                "All three questions are optional. You can come back anytime.",
                "三个问题都可以跳过，以后随时能修改。")
            ).foregroundStyle(.secondary)
          } else {
            HStack(spacing: 14) {
              InkMark(size: 52, mood: "happy")
              VStack(alignment: .leading, spacing: 5) {
                Text(tr("Your learning profile", "你的学习画像")).font(.book(.title2))
                if let focus = report?.focus(plan.profile).first {
                  Text(tr("Next · ", "建议练习 · ") + focus.drill).font(.subheadline.bold())
                    .foregroundStyle(Color.sea)
                }
                Text(
                  plan.introduction.isEmpty
                    ? tr(
                      "Tell Ink what you want to do in English.",
                      "告诉 Ink 你想用英语做什么。") : plan.introduction
                ).font(.subheadline).lineLimit(4)
              }
            }.panel(.foam)
            Picker(tr("Profile section", "查看资料"), selection: $page) {
              Text(tr("About Me", "关于我")).tag(0)
              Text(tr("My English", "英语能力")).tag(1)
              Text(tr("Ink’s Insights", "Ink 的观察")).tag(2)
            }.pickerStyle(.segmented).accessibilityIdentifier("profile-pages")
          }
          if page == 0 {
            about
          } else if let report {
            if page == 1 { english(report) } else { insights(report) }
          }
          if start == nil {
            Text(
              tr(
                "Return to Settings and tap Save to apply your changes.",
                "返回设置后点「保存」即可应用修改。")
            ).font(.footnote).foregroundStyle(.secondary)
          }
        }.padding(.horizontal, 18).padding(.bottom, 32)
      }.scrollDismissesKeyboard(.interactively).onChange(of: page) { _, _ in
        proxy.scrollTo("top", anchor: .top)
      }
    }.canvas().navigationTitle(tr("My Profile", "个人资料"))
      .navigationBarTitleDisplayMode(.inline)
      .onAppear {
        report = store.profileReport
        previous = ProfileReport(store.data, index: store.index, today: Day.add(store.today, -28))
      }
      .alert(
        tr("Correct Ink", "纠正 Ink"),
        isPresented: Binding(
          get: { correcting != nil },
          set: { if !$0 { correcting = nil } }), presenting: correcting
      ) { skill in
        TextField(tr("What should Ink change?", "你希望 Ink 如何调整？"), text: $correction)
        Button(tr("Apply", "应用")) {
          plan.profile.corrections[skill.id] = correction.clean
          plan.profile.hidden.remove(skill.id)
        }.disabled(correction.clean.isEmpty || correction.count > 500)
        Button(tr("Cancel", "取消"), role: .cancel) {}
      } message: { _ in
        Text(
          tr(
            "Your note replaces this advice. Scores stay unchanged.",
            "你的说明会替换这条建议，原有作答和分数保持不变。"))
      }
  }

  private var level: Binding<String> {
    Binding(
      get: { plan.profile.unsure ? "" : plan.level },
      set: { value in
        plan.profile.unsure = value.isEmpty
        if !value.isEmpty { plan.level = value }
      })
  }
  @ViewBuilder private var about: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(tr("What would you like to do in English?", "你希望用英语做什么？")).font(.headline)
      TextField(tr("Describe a goal", "填写学习目标"), text: $plan.goal, axis: .vertical)
        .lineLimit(1...5).accessibilityIdentifier("profile-goal")
      if welcome {
        ForEach([tr("Travel", "旅行交流"), tr("Work meetings", "工作会议"), tr("Exams", "考试")], id: \.self)
        { goal in
          Button {
            var parts = plan.goal.components(separatedBy: ", ").filter { !$0.isEmpty }
            if parts.contains(goal) { parts.removeAll { $0 == goal } } else { parts.append(goal) }
            plan.goal = parts.joined(separator: ", ")
          } label: {
            Label(goal, systemImage: plan.goal.contains(goal) ? "checkmark.circle.fill" : "circle")
          }
        }
      }
      Divider()
      HStack {
        Text(welcome ? tr("Your English level?", "你的英语水平如何？") : tr("Self-assessed level", "自评水平"))
          .font(.headline)
        Spacer()
        Picker(tr("Self-assessed level", "自评水平"), selection: level) {
          Text(tr("Not sure", "暂不确定")).tag("")
          ForEach(["A1", "A2", "B1", "B2", "C1", "C2"], id: \.self) { Text($0).tag($0) }
        }.pickerStyle(.menu).accessibilityIdentifier("profile-level")
      }
      if welcome {
        Text(
          tr(
            "A1–A2 · everyday basics   B1–B2 · independent use   C1–C2 · advanced use",
            "A1 至 A2 能进行基础交流，B1 至 B2 能独立沟通，C1 至 C2 能熟练表达。")
        )
        .font(.footnote).foregroundStyle(.secondary)
      }
      TextField(ProfileField.exam.placeholder, text: field(.exam)).accessibilityIdentifier(
        "profile-exam")
    }.panel()
    SectionTitle(welcome ? tr("What interests you?", "你对什么感兴趣？") : tr("Interests", "兴趣话题"))
    StudyInterestGrid(value: $plan.interest)
    TextField(
      tr("Add topics, separated by commas", "添加话题，用逗号分隔"), text: $plan.interest, axis: .vertical
    )
    .lineLimit(1...5).panel().accessibilityIdentifier("interest-input")
    if !welcome {
      VStack(alignment: .leading, spacing: 16) {
        ForEach(ProfileField.allCases.filter { $0 != .exam }, id: \.rawValue) { item in
          Text(item.title).font(.subheadline.bold())
          TextField(item.placeholder, text: field(item), axis: .vertical).lineLimit(1...5)
            .accessibilityIdentifier("profile-" + item.rawValue)
          Divider()
        }
        Toggle(
          tr("Use extra details with online Ink", "允许在线 Ink 使用补充资料"), isOn: $plan.profile.online
        )
        .accessibilityIdentifier("profile-online")
        Text(
          tr(
            "When enabled, DeepSeek receives these details, exam results, focus areas and corrections for coaching, examples, courses and Live Chat. Existing goal, level and topic settings still apply. Passage questions stay separate.",
            "开启后，DeepSeek 会收到补充资料、考试成绩、练习重点和纠正说明，用于辅导、例句、课程和对话。原有目标、水平和兴趣设置继续生效。文章提问保持独立。")
        )
        .font(.footnote).foregroundStyle(.secondary)
      }.panel()
      schedule
      Text(tr("Manage photos and original clips in Settings.", "请在设置中管理配图与原声素材。")).font(.footnote)
    }
  }
  private func field(_ key: ProfileField) -> Binding<String> {
    Binding(get: { plan.profile[key] }, set: { plan.profile[key] = $0 })
  }
  private var schedule: some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionTitle(tr("Usual study time", "常规学习时间"))
      Picker(
        tr("Daily budget", "每日时长"),
        selection: Binding(
          get: { plan.profile.minutes ?? 0 },
          set: { plan.profile.minutes = $0 == 0 ? nil : $0 })
      ) {
        Text(tr("Use word goals", "按词数安排")).tag(0)
        ForEach([5, 10, 15, 20, 25, 30, 40, 45, 60], id: \.self) { n in
          Text(tr("\(n) min", "\(n) 分钟")).tag(n)
        }
      }.accessibilityIdentifier("profile-minutes")
      if plan.profile.minutes != nil {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 45))]) {
          ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
            let selected = plan.profile.weekdays.contains(day)
            Button {
              if selected {
                plan.profile.weekdays.remove(day)
              } else {
                plan.profile.weekdays.insert(day)
              }
            } label: {
              Text(Calendar.current.shortWeekdaySymbols[day - 1]).font(.footnote.bold())
                .frame(maxWidth: .infinity, minHeight: 44).background(
                  selected ? Color.foam : Color.paper, in: Capsule())
            }.accessibilityAddTraits(selected ? .isSelected : [])
          }
        }
        Text(
          tr(
            "No selection means every day. Other days use word goals. Today's override takes priority.",
            "不选日期表示每天都使用这个时长。其他日期按词数安排。临时调整仅对当天生效。")
        ).font(.footnote)
      }
    }.panel()
  }
  @ViewBuilder private func english(_ r: ProfileReport) -> some View {
    Text(
      tr("Self-assessment · ", "用户自评 · ") + plan.displayedLevel
        + (plan.profile[.exam].isEmpty ? "" : " · " + plan.profile[.exam])
    ).font(.headline)
    Text(
      tr(
        "All records · \(r.seen.count) words studied, \(r.recognized.count) recalled by meaning, \(r.spoken.count) expressions used aloud without hints.",
        "全部记录中练过 \(r.seen.count) 个词，最近一次识义通过 \(r.recognized.count) 个，独立说出过 \(r.spoken.count) 个表达。")
    ).panel(.foam)
    Text(tr("Last 28 days · successes / attempts", "近 28 天 · 成功次数 / 有效次数")).font(.headline)
    if let previous {
      let comparable = EnglishSkill.allCases.filter { previous[$0].total >= 3 && r[$0].total >= 3 }
      if !comparable.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          Text(tr("Previous 28 days → last 28 days", "前 28 天 → 近 28 天")).font(.subheadline.bold())
          ForEach(comparable) { skill in
            HStack {
              Text(skill.title)
              Spacer()
              Text(previous[skill].fraction + " → " + r[skill].fraction).monospacedDigit()
            }
          }
          Text(tr("Exercise difficulty may vary.", "两段时间的题目难度可能有差异。")).font(.footnote)
        }.panel(.butter)
      }
    }
    ForEach(EnglishSkill.allCases) { skill in
      let score = r[skill]
      DisclosureGroup {
        VStack(alignment: .leading, spacing: 8) {
          Text(basis(skill))
          if score.total < 3 {
            Text(tr("More practice needed to suggest a focus.", "记录不足，暂不判断是否需要加强。"))
          }
          ForEach(Array(score.examples.enumerated()), id: \.offset) { _, text in Text("• " + text) }
        }.font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
      } label: {
        HStack {
          Text(skill.title)
          Spacer()
          Text(score.total == 0 ? tr("No data", "暂无记录") : score.fraction).monospacedDigit()
        }
      }.panel().accessibilityIdentifier("evidence-" + skill.id)
    }
    Text(
      tr(
        "Edited transcripts excluded · \(r.edited). Live Chat tasks completed across saved sessions · \(r.achieved)/\(r.liveTasks).",
        "已排除 \(r.edited) 次修订转写。已保留的 Live Chat 会话中，完成沟通任务 \(r.achieved)/\(r.liveTasks) 次。")
    ).font(.footnote)
  }
  private func basis(_ skill: EnglishSkill) -> String {
    switch skill {
    case .vocabulary:
      return tr(
        "Latest result per word and exercise, including self-ratings. Hinted answers do not count as independent.",
        "每个词每种题型取最近一次，包含自评。使用提示不计入独立完成。")
    case .reading: return tr("Reading quizzes and course comprehension checks.", "阅读测验与课程阅读理解题。")
    case .listening:
      return tr(
        "Listening quizzes, course checks and dictation. Transcripts may have been visible.",
        "听力测验、课程听力和听写。作答时可能看过原文。")
    case .speaking:
      return tr(
        "Voice answers in courses and situation drills. Pronunciation is not scored.",
        "统计课程和情景练习中的语音作答，独立答对计为成功，不评估发音。")
    case .writing:
      return tr(
        "Typed course and situation replies. Edited transcripts are excluded.",
        "课程和情景练习中打字作答，排除修订转写。")
    case .grammar:
      return tr(
        "Course feedback on grammar among unassisted, relevant answers.", "仅统计课程中无提示且切题的作答，按语法反馈计算。"
      )
    case .transfer: return tr("Independent course retests in a different context.", "课程中换场景后的独立复测。")
    }
  }

  @ViewBuilder private func insights(_ r: ProfileReport) -> some View {
    let focus = r.focus(plan.profile)
    SectionTitle(tr("What to practise", "接下来练什么"))
    Text(
      tr(
        "Ink suggests a focus after at least 3 results with fewer than 2 in 3 successful. Suggestions refresh with your records.",
        "近 28 天有至少 3 次记录且成功比例低于三分之二时，Ink 会建议加强练习。建议随记录更新。")
    )
    .font(.footnote).foregroundStyle(.secondary)
    if focus.isEmpty && plan.profile.corrections.isEmpty {
      Text(
        tr(
          "No focus suggested yet. See My English for the evidence.",
          "暂时没有需要加强的建议。你可以在「英语能力」查看作答依据。")
      ).panel()
    }
    ForEach(
      EnglishSkill.allCases.filter { focus.contains($0) || plan.profile.corrections[$0.id] != nil }
    ) { skill in
      VStack(alignment: .leading, spacing: 10) {
        Text(skill.title + " · " + r[skill].fraction).font(.headline)
        Text(plan.profile.corrections[skill.id] ?? skill.drill)
        DisclosureGroup(tr("Why this suggestion?", "查看依据")) {
          Text(basis(skill)).font(.footnote)
          ForEach(Array(r[skill].examples.enumerated()), id: \.offset) { _, text in
            Text(text).font(.footnote)
          }
        }
        HStack {
          Button(tr("Correct Ink", "纠正 Ink")) {
            correcting = skill
            correction = plan.profile.corrections[skill.id] ?? ""
          }.accessibilityIdentifier("correct-" + skill.id)
          Spacer()
          Button(tr("Remove", "删除"), role: .destructive) {
            plan.profile.hidden.insert(skill.id)
            plan.profile.corrections[skill.id] = nil
          }.accessibilityIdentifier("remove-" + skill.id)
        }
        if let start, plan.profile.corrections[skill.id] == nil {
          Button(tr("Save & practise with Ink", "保存并向 Ink 请求练习")) {
            start([], tr("Give me a practice task for ", "请给我一道练习，重点是") + skill.drill)
          }.buttonStyle(Primary())
        }
      }.panel()
    }
    if !r.weak.isEmpty, let start {
      Button(tr("Save & revisit \(r.weak.count) exercises", "保存并复练 \(r.weak.count) 道题")) {
        start(r.weak, "")
      }.buttonStyle(Primary()).accessibilityIdentifier("profile-practice")
    }
    if !plan.profile.hidden.isEmpty || !plan.profile.corrections.isEmpty {
      Button(tr("Restore Ink suggestions", "恢复 Ink 的建议")) { details = true }
        .confirmationDialog(
          tr("Remove corrections and restore hidden suggestions?", "清除已填写的纠正说明并恢复隐藏建议？"),
          isPresented: $details
        ) {
          Button(tr("Restore", "恢复"), role: .destructive) {
            plan.profile.hidden.removeAll()
            plan.profile.corrections.removeAll()
          }
        }
    }
    ForEach(
      r.topics.keys.sorted().filter {
        (r.topics[$0] ?? 0) >= 3 && !plan.interest.key.contains($0.key)
          && !plan.profile.hidden.contains("topic." + $0.key)
      }, id: \.self
    ) { topic in
      VStack(alignment: .leading, spacing: 12) {
        Text(
          tr(
            "You saved \(r.topics[topic] ?? 0) items about \(topic). Add it to your interests?",
            "你收藏了 \(r.topics[topic] ?? 0) 份与「\(topic)」相关的材料。加入长期兴趣吗？"))
        HStack {
          Button(tr("Add", "加入")) {
            plan.interest = [plan.interest, topic].filter { !$0.isEmpty }.joined(separator: ", ")
          }
          Spacer()
          Button(tr("Dismiss", "忽略")) { plan.profile.hidden.insert("topic." + topic.key) }
        }
      }.panel(.butter)
    }
    SectionTitle(tr("Study habits", "学习习惯"))
    VStack(alignment: .leading, spacing: 10) {
      Text(
        tr(
          "\(r.activity.count) active days in 28 days · \(r.hints) hints used",
          "近 28 天学习了 \(r.activity.count) 天，有 \(r.hints) 次作答使用提示。"))
      let timed = r.sessions.filter { $0 > 0 }
      if !timed.isEmpty,
        let hour = r.hours.keys.sorted().max(by: { (r.hours[$0] ?? 0) < (r.hours[$1] ?? 0) })
      {
        let average = timed.reduce(0, +) / timed.count
        Text(
          tr(
            "\(timed.count) timed sessions · average \(average) seconds. Most frequent start hour · \(hour):00",
            "\(timed.count) 次可估算时长的学习，平均每次 \(average) 秒。最常开始作答的时段为 \(hour) 点。"))
      }
      if let minutes = plan.profile.minutes, timed.count >= 3,
        timed.reduce(0, +) / timed.count < minutes * 30
      {
        Text(
          tr(
            "Try splitting your usual session into two. The daily budget stays the same.",
            "可以试试分两次学习，常规学习总时长保持不变。"))
      }
      Text(
        tr(
          "Time is estimated between submissions on this phone. A break over 5 minutes starts a new session.",
          "系统用本机相邻作答的时间差估算时长，间隔超过 5 分钟另计一次。")
      ).font(.footnote).foregroundStyle(.secondary)
    }.panel()
    SectionTitle(tr("Next-day and later tests", "跨天复测表现"))
    VStack(alignment: .leading, spacing: 12) {
      if r.methods.isEmpty {
        Text(tr("Waiting for a scored test on a later day.", "等待在另一天完成有对错记录的复测。"))
      }
      ForEach(Mode.allCases) { mode in
        if let score = r.methods[mode] {
          HStack {
            Text(mode.name)
            Spacer()
            Text(score.fraction).monospacedDigit()
          }
        }
      }
      Text(
        tr(
          "Grouped by the prior exercise. Each word contributes one later test in 28 days. Different words and gaps can affect results. These counts do not establish which method works best.",
          "按上次练习题型分组，显示近 28 天跨天复测答对次数与总次数，每词最多一次。词汇难度和复测间隔有差异，不能据此判定哪种方法更有效。")
      )
      .font(.footnote).foregroundStyle(.secondary)
    }.panel()
  }
}
