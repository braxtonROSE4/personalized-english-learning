import SwiftUI

struct Assistant: View {
  @EnvironmentObject var s: Store
  @ObservedObject var session: AgentSession
  @State var settings = false
  @State var clearing = false
  @State private var history = false
  @State var preview = false
  @State var planning = false
  @State private var shortcuts = false
  @State var expanded = false
  @State private var localRound: Round?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var type
  private func practise(_ cards: [TaskCard]) {
    guard !cards.isEmpty else { return }
    localRound = Round(cards: Array(cards.prefix(10)), remaining: Array(cards.dropFirst(10)))
  }
  private func fill(_ text: String) {
    session.input = text
    focused = true
  }
  func hint(_ text: String, id: String) -> some View {
    Button {
      guard session.input.isEmpty else { return }
      fill(text)
    } label: {
      HStack(spacing: 10) {
        Text(text).font(.callout).multilineTextAlignment(.leading)
        Spacer()
        Image(systemName: "arrow.up.right").font(.footnote)
      }.foregroundStyle(Color.sea).padding(.vertical, 10).frame(minHeight: 46)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier(id)
  }
  private var top: some View {
    HStack(spacing: 8) {
      Button {
        focused = false
        dismiss()
      } label: {
        Image(systemName: "chevron.left").font(.body.weight(.medium)).iconButton()
      }.accessibilityLabel(tr("Back", "返回")).accessibilityIdentifier("agent-close")
      Button {
        focused = false
        history = true
      } label: {
        Image(systemName: "clock.arrow.circlepath").font(.body.weight(.medium)).iconButton()
      }.accessibilityLabel(tr("History", "会话历史")).accessibilityIdentifier("agent-history")
      Spacer(minLength: 0)
      if !session.visibleMessages(s.data).isEmpty || session.passage != nil {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 5) { InkMark(size: 27); Text("Ink").font(.headline) }.fixedSize()
          InkMark(size: 27)
        }
      }
      Spacer(minLength: 0)
      Button {
        focused = false
        session.leavePassageForPlan(in: s.data.askID)
        shortcuts = true
      } label: {
        ViewThatFits(in: .horizontal) {
          Label(tr("Adjust plan", "调整计划"), systemImage: "calendar")
            .font(.subheadline.weight(.medium)).fixedSize().padding(.horizontal, 14)
            .frame(minHeight: 44).background(Color.sheet, in: Capsule())
          Image(systemName: "calendar").font(.body.weight(.medium)).iconButton()
        }
      }.accessibilityLabel(tr("Adjust plan", "调整计划")).accessibilityIdentifier("adjust-plan")
        .disabled(busy)
      Menu {
        Button(tr("Settings", "设置")) { settings = true }
        if s.data.messages.isEmpty, s.data.ownsReceipt, let undo = s.data.undo, undo.revision == s.data.revision,
          (undo.backup?.day ?? s.today) == s.today, s.data.pending == nil
        {
          Button(tr("Undo last change", "撤销上次修改")) { s.undo() }
            .disabled(busy).accessibilityIdentifier("undo")
        }
        Button(tr("Clear conversation", "清空对话"), role: .destructive) { clearing = true }.disabled(
          busy)
      } label: {
        Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Circle())
      }
      .accessibilityLabel(tr("Agent menu", "对话菜单"))
    }.padding(.horizontal, 17).padding(.vertical, 6).foregroundStyle(Color.ink).background(
      Color.paper)
  }
  private var intro: some View {
    VStack(spacing: 14) {
      InkMark(size: 84)
      Text("Ink").font(.editorial(26, italic: true))
      Text(tr("Today", "今天")).font(.footnote).foregroundStyle(.secondary).padding(.top, 27)
    }.frame(maxWidth: .infinity).padding(.top, 16)
  }
  private var planSheet: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          CourseLink(input: session.input)
          VStack(spacing: 0) {
            ForEach(InkAdjustment.allCases, id: \.self) { mode in
              NavigationLink {
                InkPlanEditor(mode: mode) { request in
                  session.input =
                    session.input.clean.isEmpty ? request : session.input + "\n" + request
                  shortcuts = false
                }
              } label: {
                HStack(spacing: 14) {
                  Image(systemName: mode.symbol).frame(width: 42, height: 42).background(
                    mode.tint, in: Circle())
                  Text(mode.title).font(.body.weight(.medium))
                  Spacer()
                  Image(systemName: "chevron.right").font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                }.padding(.vertical, 12).contentShape(Rectangle())
              }.accessibilityIdentifier("edit-" + mode.rawValue).disabled(busy)
              Divider()
            }
          }.foregroundStyle(Color.ink).buttonStyle(.plain)
          DisclosureGroup(tr("More ways to practise", "更多练习方式")) {
            StudyDesk(session: session, focused: $focused).padding(.top, 12)
          }.accessibilityIdentifier("more-ideas")
        }.padding(20)
      }.canvas().navigationTitle(tr("Adjust plan", "调整计划")).navigationBarTitleDisplayMode(.inline)
        .toolbar { Close() }
        .onChange(of: session.input) { _, _ in shortcuts = false }
    }.presentationDetents([.large]).presentationDragIndicator(.visible)
  }
  @FocusState var focused: Bool
  @ViewBuilder private var suggestion: some View {
    if s.presentingAgent, let question = s.suggestedQuestion, session.context == nil, session.passage == nil,
      session.input.isEmpty, !busy, s.data.pending == nil, session.failure.isEmpty,
      s.data.messages.last?.user != true
    {
      hint(question, id: "use-question").accessibilityLabel(s.visiblePage.title + ". " + question)
    }
  }
  var busy: Bool { !session.status.isEmpty }
  var body: some View {
    let messages = session.visibleMessages(s.data)
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if let passage = session.passage {
            VStack(alignment: .leading, spacing: 8) {
              Label(passage.kind.label, systemImage: passage.kind.icon)
                .font(.subheadline).foregroundStyle(Color.sea)
              Text(passage.title).font(.book(.title2)).fixedSize(horizontal: false, vertical: true)
            }.padding(.top, 12)
            if messages.isEmpty { passageSuggestions }
          } else if messages.isEmpty {
            intro
            Text(
              session.context.map {
                tr("What would you like to know about “\($0.title)”?", "关于「\($0.title)」，你想了解什么？")
              } ?? tr("What would you like to practise today?", "今天想练什么？")
            )
            .font(.body).padding(14).background(Color.sheet, in: RoundedRectangle(cornerRadius: 18))
            if session.context == nil && !busy && session.input.isEmpty && s.data.pending == nil {
              VStack(spacing: 0) {
                suggestion
                Divider()
                hint(tr("I only have 5 minutes today.", "今天只有 5 分钟。"), id: "suggest-time")
                Divider()
                hint(tr("Mix F1 and IELTS for two weeks.", "接下来两周，搭配 F1 和雅思词汇。"), id: "suggest-mix")
              }
            }
          }
          if AgentSession.testClient == nil && Vault.get("DeepSeek").isEmpty {
            Button {
              settings = true
            } label: {
              Line(
                icon: "key", title: tr("Connect DeepSeek", "连接 DeepSeek"),
                detail: tr("Use your own key in Settings", "在设置中填写个人密钥")
              ).panel(.butter)
            }.buttonStyle(.plain)
          }
          ForEach(messages) { m in
            VStack(alignment: .leading, spacing: 8) {
              if let c = m.context { Label(c, systemImage: "paperclip").font(.caption) }
              if !m.user, let tools = m.tools, !tools.isEmpty {
                AgentActivity(
                  message: m, tools: tools,
                  pending: s.data.pending != nil && m.id == s.data.messages.last?.id)
              } else {

                StudyText(m.text, source: "Ink", size: 17)
                References(sources: m.sources ?? [])
              }
            }.padding(m.user ? 14 : 13).background(
              m.user ? InkUI.blue : Color.sheet,
              in: UnevenRoundedRectangle(
                topLeadingRadius: 20, bottomLeadingRadius: 20,
                bottomTrailingRadius: m.user ? 5 : 20, topTrailingRadius: 20)
            ).padding(.leading, m.user ? 36 : 0).frame(
              maxWidth: .infinity, alignment: m.user ? .trailing : .leading)
          }
          if busy {
            HStack {
              ProgressView()
              Text(session.status).font(.subheadline)
            }
          }
          if !session.failure.isEmpty || (messages.last?.user == true && !busy
            && messages.last?.passageID == session.passage?.id) {
            interruptedRequest
          }
          if !messages.isEmpty, s.data.ownsReceipt, let u = s.data.undo, s.data.lastApplied != nil,
            session.passage == nil || (messages.last?.tools != nil && messages.last?.id == s.data.messages.last?.id),
            s.data.pending == nil,
            !busy,
            s.data.messages.last?.tools != nil
              || u.revision == s.data.revision && (u.backup?.day ?? s.today) == s.today
          {
            VStack(alignment: .leading, spacing: 10) {
              let current = u.revision == s.data.revision && (u.backup?.day ?? s.today) == s.today
              let changed = u.ids.compactMap { s.index[$0] }
              HStack(spacing: 8) {
                Image(systemName: current ? "checkmark.circle.fill" : "clock")
                Text(current ? tr("Changes saved", "已保存修改") : tr("Last change", "上次修改"))
                Spacer()
              }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.sea)
              if current {
                if let available = s.availableMinutes, u.backup?.state?.budget(s.today) != available
                {
                  TimeChangeCard(
                    prior: u.backup?.state?.budget(s.today) ?? u.backup?.course?.plan.minutes,
                    minutes: available)
                }
                if u.plan != s.data.plan { PlanComparison(before: u.plan, after: s.data.plan) }
                if let old = u.backup?.course?.current, let new = s.course?.current,
                  old.id == new.id, old.day != new.day
                {
                  ChangeRow(title: tr("Next lesson", "下一课"), before: old.day, after: new.day)
                }
                if changed.contains(where: { $0.kind == .word })
                  || u.backup?.state?.blend != s.learner.blend
                {
                  WordAllocation()
                }
              }
              if let drill = s.learner.drills.first, drill.id != u.backup?.state?.drills.first?.id {
                DrillLink(drill: drill)
              }
              let words = changed.filter { $0.kind == .word }
              if !words.isEmpty && s.learner.mix(s.today) != nil && !s.schedule.cards.isEmpty {
                Button(tr("Start the next round", "开始下一轮")) { practise(s.schedule.cards) }
                  .buttonStyle(Primary())
              } else if !words.isEmpty {
                Button(tr("Practise this list", "练这组词")) {
                  practise(words.map { TaskCard(item: $0, mode: .meaning) })
                }.buttonStyle(Primary())
              }
              ForEach(u.ids.filter { s.index[$0]?.kind != .word }, id: \.self) { id in
                if let m = s.index[id] {
                  NavigationLink {
                    MaterialView(item: m)
                  } label: {
                    LessonResult(item: m)
                  }.buttonStyle(.plain).accessibilityIdentifier("result-" + m.kind.rawValue)
                }
              }

              if current {
                DisclosureGroup(tr("Daily details", "今日详情")) {
                  Text(s.todayReceipt).font(.subheadline).frame(
                    maxWidth: .infinity, alignment: .leading
                  ).padding(.top, 6)
                }.font(.subheadline).foregroundStyle(Color.sea)
                Divider()
                Button {
                  s.undo()
                } label: {
                  Label(tr("Undo changes", "撤销修改"), systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.medium))
                }.accessibilityIdentifier("undo")
                  .frame(minHeight: 44)
              } else {
                Text(tr("Undo expires after edits, study or a new day.", "已跨天或产生新的记录，无法撤销。"))
                  .font(.footnote).foregroundStyle(.secondary)
              }
            }.panel()
          }
          if let draft = s.data.pending {
            Text(tr("Review or discard the pending changes before sending.",
                    "请先处理待确认的修改，再继续提问。"))
              .font(.subheadline).accessibilityIdentifier("agent-pending")
            Button {
              preview = true
            } label: {
              Line(
                icon: "doc.text.magnifyingglass", title: tr("Review changes", "查看修改"),
                detail: draft.items.isEmpty
                  ? tr("Study plan", "学习计划")
                  : tr(
                    draft.items.count == 1
                      ? "1 item awaiting approval" : "\(draft.items.count) items awaiting approval",
                    "\(draft.items.count) 条材料，尚未应用")
              ).panel(.butter)
            }.buttonStyle(.plain).accessibilityIdentifier("review")
          }
          if !messages.isEmpty {
            suggestion
            passageSuggestions
          }
          Color.clear.frame(height: 1).id("bottom")
        }.padding(.horizontal, 20).padding(.bottom, 12)
      }.scrollDismissesKeyboard(.interactively)
        .onChange(of: s.data.lastApplied) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        .onChange(of: s.data.askID) { _, _ in
          focused = false
          expanded = false
          if !s.data.messages.isEmpty { proxy.scrollTo("bottom", anchor: .bottom) }
        }
        .onChange(of: messages.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        .onChange(of: session.status) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        .onAppear { if !messages.isEmpty || s.data.pending != nil { proxy.scrollTo("bottom", anchor: .bottom) } }
    }.navigationDestination(isPresented: $planning) {
      CourseHub(seed: session.input, requested: true)
    }.canvas()
      .toolbar(.hidden, for: .navigationBar)
      .toolbar(.hidden, for: .tabBar)
      .safeAreaInset(edge: .top, spacing: 0) { top }
      .fullScreenCover(item: $localRound) { round in Drill(round: round).modifier(ErrorPresenter())
      }
      .sheet(isPresented: $history) { ConversationList(session: session) }
      .sheet(isPresented: $shortcuts) { planSheet }
      .safeAreaInset(edge: .bottom) { composer }
      .sheet(isPresented: $settings) { Settings() }
      .sheet(isPresented: $preview) { if let b = s.data.pending { PreviewChanges(batch: b) } }
      .confirmationDialog(
        tr("Clear the entire conversation and pending draft?", "清空整个会话和待确认的草稿？"), isPresented: $clearing,
        titleVisibility: .visible
      ) {
        Button(tr("Clear", "清空"), role: .destructive) {
          s.deleteAsk(s.data.askID)
        }
      }
  }
}
private struct AgentActivity: View {
  let message: Message
  let tools: [String]
  let pending: Bool
  private var displayText: String {
    let prefix = tr("Awaiting approval · ", "等待确认 · ")
    return pending && message.text.hasPrefix(prefix)
      ? String(message.text.dropFirst(prefix.count)) : message.text
  }
  var body: some View {
    let sources = message.sources ?? []
    let labels = [
      "read_profile": tr("Learning profile", "学习档案"),
      "study_evidence": tr("Recent answers", "近期作答"),
      "vocabulary_status": tr("Vocabulary", "词汇进度"), "review_status": tr("Review schedule", "复习安排"),
      "course_status": tr("Course progress", "课程进度"), "find_material": tr("Library", "资料库"),
      "web_search": tr("Web search", "联网查找资料"), "make_material": tr("New material", "新学习材料"),
      "today_minutes": tr("Today’s study time", "今日学习时间"), "update_plan": tr("Study goals", "学习目标"),
      "suggest_profile": tr("My Profile", "个人资料"),
      "follow_topic": tr("Interests", "兴趣"), "remove_list": tr("Word lists", "词单"),
      "move_lesson": tr("Lesson date", "课程日期"),
      "add_vocabulary": tr("New vocabulary", "新增词汇"),
      "focus_vocabulary": tr("Word selection", "选词偏好"),
      "correct_expression": tr("Correction", "表达纠正"),
      "speaking_drill": tr("Speaking practice", "口语练习"),
      "simplify_material": tr("Simplified material", "简化材料"),
    ]
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 9) {
        AgentOrb().frame(width: 28, height: 28).accessibilityHidden(true)
        Text(pending ? tr("Ready for review", "请确认修改") : "Ink").font(
          .subheadline.weight(.semibold)
        ).foregroundStyle(Color.sea)
      }
      StudyText(displayText, source: "Ink", size: 21)
      if !sources.isEmpty {
        DisclosureGroup {
          References(sources: sources).padding(.top, 6)
        } label: {
          Label(
            tr(
              sources.count == 1 ? "1 source" : "\(sources.count) sources", "\(sources.count) 个来源"),
            systemImage: "link")
        }.font(.subheadline.weight(.medium))
      }
      DisclosureGroup(tr("Actions", "操作记录")) {
        VStack(alignment: .leading, spacing: 9) {
          ForEach(Array(tools.enumerated()), id: \.offset) { _, tool in
            Label(
              labels[tool] ?? tool.replacingOccurrences(of: "_", with: " ").capitalized,
              systemImage: "checkmark"
            ).font(.subheadline)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(13).background(
          Color.sheet, in: RoundedRectangle(cornerRadius: 15))
      }.font(.footnote).accessibilityIdentifier("actions-" + message.id)
    }.tint(Color.sea)
  }
}
struct PreviewChanges: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let batch: Batch
  func detail(_ m: Material) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      if m.kind == .reading || m.kind == .listening {
        InkMaterialImage(item: m, height: 154)
      }
      Text(m.title).font(.book())
      Text(m.body).font(.editorial(20, relativeTo: .body)).lineSpacing(5)
      if let h = m.hint { Text(h).font(.subheadline).foregroundStyle(.secondary) }
      ForEach(
        Array([m.example, m.opener, m.reply, m.prompt].compactMap { $0 }.enumerated()), id: \.offset
      ) { _, line in Text(line) }
      if let topic = m.topic {
        Label(topic, systemImage: "tag").font(.caption).foregroundStyle(Color.sea)
      }
      if let words = m.words { Text(words.joined(separator: ", ")).font(.caption.bold()) }
      ForEach(Array((m.quiz ?? []).enumerated()), id: \.offset) { _, q in
        Divider()
        Text(q.question).bold()
        ForEach(q.choices.indices, id: \.self) { i in
          Label(q.choices[i], systemImage: i == q.answer ? "checkmark.circle" : "circle")
        }
        Text(q.reason).font(.footnote).foregroundStyle(.secondary)
      }
      References(sources: m.sources ?? [])
    }
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          HStack(spacing: 14) {
            AgentOrb().frame(width: 52, height: 52).accessibilityHidden(true)
            Text(
              !batch.items.isEmpty
                ? tr("New materials", "新的学习材料")
                : batch.plan != nil
                  ? tr("Your new targets", "调整学习目标") : tr("Your next steps", "接下来的安排")
            )
            .font(.editorial(30, relativeTo: .title))
          }
          if let op = batch.change {
            if let minutes = op.state.budget(s.today), minutes != s.availableMinutes {
              TimeChangeCard(
                prior: s.course?.budget(s.today, s.due.count).minutes ?? s.availableMinutes,
                minutes: minutes)
            }
            if batch.plan == nil || op.operations.count > 1 {
              Text(op.notice.joined(separator: "\n")).lineSpacing(4).panel(.mist)
            }
          }
          if batch.revision != s.data.revision || (batch.change?.day ?? s.today) != s.today {
            Text(
              tr(
                "New study activity since this draft. Discard it and ask again.",
                "生成草稿后有新的学习记录，请放弃草稿并重新生成。")
            ).panel(.butter)
          }
          if let p = batch.plan {
            VStack(alignment: .leading, spacing: 14) {
              if !p.interest.isEmpty && p.interest == s.data.plan.interest {
                Label(p.interest, systemImage: "bookmark").foregroundStyle(Color.sea).font(
                  .subheadline.weight(.medium))
              }
              PlanComparison(before: s.data.plan, after: p)
              if p.daily != s.data.plan.daily || p.reviewCap != s.data.plan.reviewCap || p.total != s.data.plan.total
                || p.end != s.data.plan.end
              {
                let usual = p.end.isEmpty ? p.daily : p.quota(s.first.count - s.learned, day: s.today)
                let quota = s.wordLimit(
                  for: usual, minutes: batch.change?.state.budget(s.today) ?? s.availableMinutes, plan: p)
                let remaining = max(0, quota - s.wordsDone)
                Divider()
                Text(tr("Today’s target", "今日目标")).font(.footnote.weight(.medium)).foregroundStyle(
                  Color.sea)
                Text(
                  tr(
                    "\(s.wordsDone) learned · \(remaining) to go",
                    "已学 \(s.wordsDone) 个，还差 \(remaining) 个")
                ).font(.book(.title3))
                ProgressView(value: Double(min(s.wordsDone, quota)), total: Double(max(1, quota)))
                  .tint(Color.sea)
                if quota < usual {
                  Label(
                    tr(
                      "Time available today · \(usual-quota) words deferred",
                      "按今天的可用时间，延后 \(usual-quota) 个词"), systemImage: "clock"
                  ).font(.footnote).foregroundStyle(Color.sea)
                }
                Text(tr("Your review history stays with you.", "系统会保留你的复习记录。")).font(.footnote)
                  .foregroundStyle(.secondary)
              }
            }.panel()
          }
          ForEach(batch.items) { m in
            VStack(alignment: .leading, spacing: 12) {
              if let old = s.index[m.id] {
                DisclosureGroup(tr("Original", "原内容")) { detail(old) }
                if old.kind != .word && (old.body != m.body || old.quiz != m.quiz) {
                  Text(tr("This resets reading progress and quiz answers.", "本篇完成状态和答题进度将重置。"))
                    .foregroundStyle(.orange)
                }
              }
              Text(
                (s.index[m.id] == nil ? tr("Add", "新增") : tr("Update", "修改")) + "  " + m.kind.label
              ).foregroundStyle(Color.sea).font(.caption.bold())
              detail(m)
            }.panel()
          }
        }.padding()
      }.canvas().navigationTitle(tr("Review changes", "查看修改")).navigationBarTitleDisplayMode(
        .inline
      ).toolbar { Button(tr("Back", "返回")) { dismiss() } }
        .safeAreaInset(edge: .bottom) {
          HStack {
            Button(tr("Discard", "放弃")) {
              var a = s.data
              a.pending = nil
              a.messages.append(
                Message(
                  user: false,
                  text: tr("Discarded. Your plan and materials are unchanged.", "已放弃。计划和材料都没有变化。"),
                  localOnly: true))
              if s.save(a) { dismiss() }
            }.buttonStyle(Primary(light: true))
            Button(tr("Apply", "应用")) { if s.apply(batch, fromAgent: true) { dismiss() } }
              .buttonStyle(Primary()).accessibilityIdentifier("apply").disabled(
                batch.revision != s.data.revision || (batch.change?.day ?? s.today) != s.today)
          }.padding().background(.regularMaterial)
        }
    }.modifier(ErrorPresenter())
  }
}

struct TimeChangeCard: View {
  @EnvironmentObject var s: Store
  let prior: Int?
  let minutes: Int
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label(tr("Study time", "学习时长"), systemImage: "clock").font(.footnote.weight(.semibold))
        .foregroundStyle(Color.sea)
      HStack {
        if let prior {
          VStack(alignment: .leading, spacing: 6) {
            Text(tr("Before", "原计划")).font(.subheadline)
            Text(tr("\(prior) min", "\(prior) 分钟")).font(.book(.title2)).foregroundStyle(.secondary)
          }
          Spacer()
          Image(systemName: "arrow.right").accessibilityHidden(true)
          Spacer()
        }
        VStack(alignment: .leading, spacing: 6) {
          Text(tr("Today only", "仅今天")).font(.subheadline)
          Text(tr("\(minutes) min", "\(minutes) 分钟")).font(.book(.title2)).foregroundStyle(
            Color.sea)
        }
      }
      if let usual = s.course?.plan.minutes {
        Divider()
        Label(
          tr("Usual schedule · \(usual) min per lesson", "常规安排 · 每课 \(usual) 分钟"),
          systemImage: "calendar"
        ).font(.footnote)
      }
      if s.course == nil {
        let remaining = max(0, s.dailyLimit - s.wordsDone)
        Text(
          tr(
            "Up to \(remaining) more words including reviews today. Your usual goal returns tomorrow.",
            "今天最多再学 \(remaining) 个词（含复习），明天恢复原目标。")
        ).font(.subheadline)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(
      InkSlip(color: InkUI.yellow))
  }
}

private struct ChangeRow: View {
  @Environment(\.dynamicTypeSize) var type
  let title: String, before: String, after: String
  var body: some View {
    let stacked = type.isAccessibilitySize || max(before.count, after.count) > 15
    let layout =
      stacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
      : AnyLayout(HStackLayout(spacing: 12))
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Color.sea)
      layout {
        Text(before.isEmpty ? tr("Not set", "未设置") : before).font(.body).foregroundStyle(.secondary)
        Image(systemName: stacked ? "arrow.down" : "arrow.right").font(.subheadline)
          .foregroundStyle(Color.sea)
          .accessibilityLabel(tr("changes to", "调整为"))
        Text(after.isEmpty ? tr("Not set", "未设置") : after).font(.book(.title3)).foregroundStyle(
          Color.ink)
      }.fixedSize(horizontal: false, vertical: true)
    }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
      .background(InkPaper(color: InkUI.blue, radius: 16)).accessibilityElement(
        children: .combine)
  }
}
private struct PlanComparison: View {
  let before: Plan, after: Plan
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      if before.total != after.total {
        ChangeRow(
          title: tr("Vocabulary goal", "词汇目标"),
          before: tr("Goal \(before.total)", "目标 \(before.total)"),
          after: tr("Goal \(after.total)", "目标 \(after.total)"))
      }
      if before.daily != after.daily {
        ChangeRow(
          title: tr("New words per day", "每日新词"), before: String(before.daily),
          after: String(after.daily))
      }
      if before.reviewCap != after.reviewCap {
        ChangeRow(title: tr("Daily review limit", "每日复习上限"),
          before: String(before.reviewCap), after: String(after.reviewCap))
      }
      if before.end != after.end {
        ChangeRow(title: tr("Target date", "目标日期"), before: before.end, after: after.end)
      }
      ForEach(ProfileField.allCases.filter { before.profile[$0] != after.profile[$0] },id: \.rawValue) { key in
        ChangeRow(title:key.title,before:before.profile[key],after:after.profile[key])
      }
      if before.displayedLevel != after.displayedLevel {
        ChangeRow(title: tr("Level", "等级"), before: before.displayedLevel, after: after.displayedLevel)
      }
      if before.interest != after.interest {
        ChangeRow(title: tr("Interests", "兴趣"), before: before.interest, after: after.interest)
      }
      if before.goal != after.goal {
        ChangeRow(title: tr("Study goal", "学习目标"), before: before.goal, after: after.goal)
      }
      if before == after { Text(tr("Your goals are unchanged.", "学习目标未改变。")).font(.subheadline) }
    }
  }
}
private struct WordAllocation: View {
  @EnvironmentObject var s: Store
  var body: some View {
    let cards = s.schedule
    VStack(alignment: .leading, spacing: 10) {
      Text(tr("Next round", "下一轮")).font(.footnote.weight(.semibold)).foregroundStyle(Color.sea)
      Text(s.distribution).font(.book(.title3)).fixedSize(horizontal: false, vertical: true)
      if !cards.cards.isEmpty {
        let total = cards.cards.count
        GeometryReader { geo in
          ZStack(alignment: .leading) {
            Capsule().fill(Color.apricot)
            Capsule().fill(Color.sea).frame(
              width: geo.size.width
                * CGFloat(s.learner.mix(s.today) == nil ? total : min(total, cards.main))
                / CGFloat(total))
          }
        }.frame(height: 7).accessibilityHidden(true)
      }
      if let mix = s.learner.mix(s.today) {
        Text(s.sourceCaption).font(.footnote)
        if mix.until != nil {
          Text(tr("Then ", "之后恢复 ") + s.listName(mix.fallback)).font(.footnote).foregroundStyle(
            .secondary)
        }
      }
    }.padding(15).frame(maxWidth: .infinity, alignment: .leading).background(
      Color.mist, in: RoundedRectangle(cornerRadius: 16))
  }
}
private struct LessonResult: View {
  let item: Material
  var body: some View {
    let words = item.body.split(whereSeparator: \.isWhitespace).count
    let count = item.quiz?.count ?? 0
    VStack(alignment: .leading, spacing: 10) {
      InkMaterialImage(item: item, height: 132)
      Label(item.kind.label, systemImage: item.kind.icon).font(.footnote.weight(.semibold))
        .foregroundStyle(Color.sea)
      Text(item.title).font(.book(.title2)).tracking(-0.45).fixedSize(
        horizontal: false, vertical: true)
      Text(tr("\(words) words  ·  \(count) questions", "\(words) 词  ·  \(count) 道题")).font(
        .subheadline
      ).foregroundStyle(.secondary)
      HStack {
        Text(item.kind == .listening ? tr("Start listening", "开始听力") : tr("Start reading", "开始阅读"))
        Spacer()
        Image(systemName: "arrow.right")
      }.font(.headline).foregroundStyle(Color.navy).padding(.horizontal, 14).frame(minHeight: 48)
        .background(Color.leaf, in: RoundedRectangle(cornerRadius: 14))
    }.foregroundStyle(Color.ink).multilineTextAlignment(.leading).contentShape(Rectangle())
  }
}

enum InkIntent {
  static func course(_ input: String) -> Bool {
    let q = input.key
    if ["how do i", "how to", "怎么", "如何", "不要", "don't", "do not"].contains(where: q.hasPrefix) {
      return false
    }
    if [
      "帮我排课", "制定学习计划", "安排周计划", "创建课程", "安排课程", "create a course", "make a study plan",
      "course plan", "plan my week", "build a course", "plan a course",
    ].contains(where: q.contains) {
      return true
    }
    // A weekday can be part of a lesson topic rather than a request for a schedule.
    if [
      "一篇", "一段", "一份听力", "一份阅读", "一组单词", "一篇文章", "a listening", "a short listening",
      "a reading", "a short reading", "an article", "a vocabulary list", "a word list",
      "a dialogue",
      "a passage",
    ].contains(where: q.contains) {
      return false
    }
    let schedule = [
      "每周", "每星期", "每周二", "周一", "周二", "周三", "周四", "周五", "周六", "周日", "每晚", "每天练", "tuesday",
      "monday", "thursday", "wednesday", "friday", "saturday", "sunday", "every day", "each week",
    ].contains(where: q.contains)
    return schedule
      && ["排课", "安排", "课程", "制定", "create", "schedule", "make a plan", "plan my", "set up"]
        .contains(where: q.contains)
  }
}

private struct InkMaterialImage: View {
  let item: Material
  let height: CGFloat
  @State private var photo: PhotoCredit?
  var body: some View {
    ZStack {
      if item.kind == .listening && photo == nil {
        InkPaper(color: InkUI.purple, radius: 16)
        Cassette(title: item.topic ?? item.kind.label, playing: false).frame(width: height * 1.25)
          .rotationEffect(.degrees(-6))
      }
      PhotoPlate(item: item, caption: $photo).frame(height: height).opacity(photo == nil ? 0 : 1)
    }.frame(height: photo == nil && item.kind != .listening ? 0 : height)
      .clipShape(RoundedRectangle(cornerRadius: 16)).accessibilityHidden(true)
  }
}

private enum InkAdjustment: String, CaseIterable {
  case time, mix, goal
  var title: String {
    switch self {
    case .time: tr("Today only", "仅限今天")
    case .mix: tr("Word mix", "词汇比例")
    case .goal: tr("Vocabulary goal", "词汇目标")
    }
  }
  var heading: String {
    switch self {
    case .time: tr("How long do you have today?", "今天能学多久？")
    case .mix: tr("What goes into your next round?", "下一轮想学哪些词？")
    case .goal: tr("Build your vocabulary", "安排词汇进度")
    }
  }
  var symbol: String {
    switch self {
    case .time: "clock"
    case .mix: "arrow.left.arrow.right"
    case .goal: "target"
    }
  }
  var tint: Color {
    switch self {
    case .time: InkUI.yellow
    case .mix: InkUI.purple
    case .goal: InkUI.blue
    }
  }
}

private struct InkPlanEditor: View {
  @EnvironmentObject private var s: Store
  let mode: InkAdjustment
  let submit: (String) -> Void
  @State private var minutes = 15
  @State private var weeks = 2
  @State private var percent = 50
  @State private var primary = ""
  @State private var secondary = ""
  @State private var total = 3000
  @State private var daily = 10
  @State private var byDate = false
  @State private var end = Date()
  @State private var loaded = false
  @Environment(\.dynamicTypeSize) private var type
  private var request: String {
    switch mode {
    case .time:
      return tr(
        "Set my study time to \(minutes) minutes for today only.", "仅今天把学习时间调整为 \(minutes) 分钟。")
    case .mix:
      return tr(
        "For \(weeks*7) days, mix \(percent)% \(primary.clean) vocabulary with \(100-percent)% \(secondary.clean) vocabulary, then return to \(secondary.clean).",
        "接下来 \(weeks*7) 天，新词按 \(percent)% \(primary.clean) 和 \(100-percent)% \(secondary.clean) 分配，之后回到 \(secondary.clean)。"
      )
    case .goal:
      if byDate {
        return tr(
          "Set my long-term vocabulary goal to \(total) words by \(Day.key(end)).",
          "把我的长期词汇目标改成在 \(Day.key(end)) 前学完 \(total) 个词。")
      }
      return tr(
        "Set my long-term vocabulary goal to \(total) words and \(daily) new words per day, with no deadline. Keep my review limit.",
        "把我的长期词汇目标改为 \(total) 个词，每天 \(daily) 个新词，取消截止日期，保留复习上限。")
    }
  }
  private func counter(_ n: Binding<Int>, _ range: ClosedRange<Int>, step: Int, caption: String)
    -> some View
  {
    HStack {
      Button {
        n.wrappedValue = max(range.lowerBound, n.wrappedValue - step)
      } label: {
        Image(systemName: "minus").iconButton()
      }
      .accessibilityLabel(tr("Decrease", "减少")).disabled(n.wrappedValue <= range.lowerBound)
      Text(caption).font(InkUI.read(34)).monospacedDigit().frame(maxWidth: .infinity)
        .minimumScaleFactor(0.65)
        .contentTransition(.numericText())
      Button {
        n.wrappedValue = min(range.upperBound, n.wrappedValue + step)
      } label: {
        Image(systemName: "plus").iconButton()
      }
      .accessibilityLabel(tr("Increase", "增加")).disabled(n.wrappedValue >= range.upperBound)
    }
  }
  private func options(_ choices: [Int], _ value: Binding<Int>, suffix: String = "") -> some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 5))
    return layout {
      ForEach(choices, id: \.self) { n in
        let active = n == value.wrappedValue
        Button {
          value.wrappedValue = n
        } label: {
          Text("\(n)" + suffix).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(
            0.65
          )
          .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(
            active ? Color.white : Color.ink
          )
          .background(active ? Color.navy : Color.sheet, in: Capsule())
        }.accessibilityAddTraits(active ? .isSelected : []).accessibilityIdentifier("choice-\(n)")
      }
    }
  }
  private var timeEditor: some View {
    VStack(spacing: 18) {
      Canvas { ctx, size in
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = size.height / 2 - 2
        let face = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.fill(face, with: .color(Color.sheet))
        var wedge = Path()
        wedge.move(to: c)
        wedge.addArc(
          center: c, radius: r, startAngle: .degrees(-90),
          endAngle: .degrees(Double(minutes) * 6 - 90), clockwise: false)
        wedge.closeSubpath()
        ctx.fill(wedge, with: .color(Color.orange.opacity(0.55)))
        ctx.stroke(face, with: .color(Color.ink.opacity(0.7)), lineWidth: 1.5)
        for i in 0...12 {
          let a = Double(i == 12 ? minutes : i * 5) * Double.pi / 30
          func point(_ length: CGFloat) -> CGPoint {
            CGPoint(x: c.x + sin(a) * length, y: c.y - cos(a) * length)
          }
          var p = Path()
          p.move(to: i == 12 ? c : point(r - 5))
          p.addLine(to: point(i == 12 ? r - 14 : r - 11))
          ctx.stroke(
            p, with: .color(Color.ink),
            style: StrokeStyle(lineWidth: i == 12 ? 3.6 : 1.6, lineCap: .round))
        }
        ctx.fill(
          Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)),
          with: .color(Color.ink))
      }.frame(height: 104).accessibilityHidden(true)
      counter($minutes, 5...60, step: 5, caption: tr("\(minutes) min", "\(minutes) 分钟"))
    }.padding(20).background(InkSlip(color: mode.tint))
  }
  private var mixEditor: some View {
    VStack(spacing: 18) {
      HStack(spacing: 8) {
        TextField(tr("Topic", "话题"), text: $primary).accessibilityIdentifier("primary-topic")
        Button {
          let swap = primary
          primary = secondary
          secondary = swap
        } label: {
          Image(systemName: "arrow.left.arrow.right").frame(width: 44, height: 44)
        }.accessibilityLabel(tr("Swap topics", "交换话题"))
        TextField(tr("Return list", "原词库"), text: $secondary).multilineTextAlignment(.trailing)
          .accessibilityIdentifier("return-topic")
      }.font(.body.weight(.medium))
      HStack {
        Text("\(percent)%")
        Spacer()
        Text("\(100-percent)%")
      }.font(InkUI.read(37)).monospacedDigit()
      Slider(
        value: Binding(get: { Double(percent) }, set: { percent = Int($0) }), in: 5...95, step: 5
      ).tint(Color.sea)
        .accessibilityLabel(tr("First topic share", "第一个话题的占比"))
    }.padding(20).background(InkPaper(color: mode.tint, radius: 22))
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text(mode.heading).font(InkUI.read(36)).tracking(-0.8).padding(.bottom, 6)
        switch mode {
        case .time:
          timeEditor
          options([5, 10, 15, 20, 30], $minutes, suffix: tr(" min", " 分"))
          let remaining = max(0, s.wordLimit(for: s.quota, minutes: minutes) - s.wordsDone)
          Text(tr("Today’s round", "今日安排")).font(.headline)
          Text(
            tr(
              "Up to \(remaining) more words including reviews today. Your usual schedule resumes tomorrow.",
              "今天最多再学 \(remaining) 个词（含复习），明天恢复原计划。")
          ).foregroundStyle(.secondary)
        case .mix:
          mixEditor
          Text(tr("For how long?", "持续多久？")).font(.headline)
          Picker(tr("Duration", "时长"), selection: $weeks) {
            ForEach([1, 2, 4], id: \.self) { w in
              Text(tr(w == 1 ? "1 week" : "\(w) weeks", "\(w) 周")).tag(w)
            }
          }.pickerStyle(.segmented)
          Text(
            tr(
              "Return to \(secondary.clean) on \(Day.add(s.today,7*weeks)).",
              "从 \(Day.add(s.today,7*weeks)) 起恢复 \(secondary.clean)。")
          ).foregroundStyle(.secondary)
        case .goal:
          Text(tr("Words to reach", "目标词汇量")).font(.headline)
          counter($total, 1...20000, step: 100, caption: total.formatted())
          options([3000, 4500, 6000, 8000], $total)
          Text(tr("Choose your pace", "学习节奏")).font(.headline)
          Picker(tr("Pace", "进度"), selection: $byDate) {
            Text(tr("New words", "每日新词")).tag(false)
            Text(tr("Finish by", "截止日期")).tag(true)
          }.pickerStyle(.segmented)
          if byDate {
            DatePicker(
              tr("Finish by", "截止日期"), selection: $end, in: Day.calendar.startOfDay(for: Date())...,
              displayedComponents: .date)
          } else {
            counter($daily, 1...20000, step: 1, caption: tr("\(daily) / day", "每天 \(daily) 个词"))
          }
          let left = max(0, total - s.first.count)
          Text(
            tr("\(s.first.count) studied · \(left) left", "已学 \(s.first.count) 个词，还剩 \(left) 个词")
          ).panel(mode.tint)
        }
      }.padding(20)
    }.scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom) {
        Button {
          submit(request)
        } label: {
          Label(tr("Review in Ink", "在 Ink 中确认"), systemImage: "arrow.up.message")
        }.buttonStyle(Primary())
          .accessibilityIdentifier("review-in-ink")
          .disabled(
            mode == .mix
              && (primary.clean.isEmpty || secondary.clean.isEmpty || primary.key == secondary.key
                || primary.count > 80 || secondary.count > 80)
          )
          .padding(18).background(Color.paper)
      }.canvas().navigationTitle(mode.title).navigationBarTitleDisplayMode(.inline)
      .onAppear {
        guard !loaded else { return }
        loaded = true
        minutes = min(60, max(5, s.availableMinutes ?? s.course?.plan.minutes ?? 15))
        primary = s.data.plan.interest.clean.isEmpty ? "F1" : s.data.plan.interest
        secondary = s.dailySource.isEmpty ? "IELTS" : s.listName(s.dailySource)
        if primary.key == secondary.key {
          primary = secondary.key == "f1" ? "Product design" : "F1"
        }
        total = s.data.plan.total
        daily = s.data.plan.daily
        byDate = !s.data.plan.end.isEmpty
        end = max(
          Day.calendar.startOfDay(for: Date()),
          Day.date(s.data.plan.end) ?? Day.date(Day.add(s.today, 90)) ?? Date())
      }
  }
}
