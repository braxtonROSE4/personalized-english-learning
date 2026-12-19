import SwiftUI

struct Ask: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  let item: Material?
  var question: String = ""
  @State var prior = ""
  var body: some View {
    NavigationStack {
      Assistant(session: s.agent).toolbar {
        ToolbarItem(placement: .cancellationAction) { Close() }
      }
    }
    .onAppear {
      audio.stop()
      s.agent.context = item
      prior = s.agent.input
      if !question.isEmpty { s.agent.input = question }
    }.onDisappear {
      if s.agent.context?.id == item?.id { s.agent.context = nil }
      s.agent.shareReviews = false
      if !question.isEmpty { s.agent.input = prior }
    }.modifier(ErrorPresenter())
  }
}
struct Assistant: View {
  @EnvironmentObject var s: Store
  @ObservedObject var session: AgentSession
  @State var settings = false
  @State var clearing = false
  @State var preview = false
  @State var planning = false
  @FocusState var focused: Bool
  var busy: Bool { !session.status.isEmpty }
  var shortcuts: [(String, String, String)] {
    let topic =
      s.data.plan.interest.clean.isEmpty
      ? (s.data.plan.goal.clean.isEmpty ? tr("a topic I choose", "我选择的话题") : s.data.plan.goal)
      : s.data.plan.interest
    let level = s.data.plan.level
    return [
      (
        "textformat.abc", tr("Build a word list", "创建词库"),
        tr(
          "Create five \(level) phrases about \(topic) with examples. Ask about my interests if missing.",
          "围绕「\(topic)」整理五个 \(level) 表达，附例句。没指定话题就先问我。")
      ),
      (
        "headphones", tr("Create listening practice", "生成听力练习"),
        tr(
          "Make a short listening lesson at \(level) about \(topic), with three questions.",
          "生成一段关于「\(topic)」的 \(level) 英文听力练习，配三道题。")
      ),
      (
        "book", tr("Write a reading lesson", "生成阅读练习"),
        tr(
          "Create a reading lesson about \(topic) at \(level). Ask if no topic.",
          "围绕「\(topic)」生成 \(level) 阅读练习，未指定话题先问我。")
      ),
      (
        "calendar", tr("Adjust my study plan", "调整学习计划"),
        tr("Help me plan for an interview in English.", "帮我调整学习计划，准备英文面试。")
      ),
    ]
  }
  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          PageHeader(tr("Study Agent", "学习 Agent"), tr("Personal lessons", "个性化学习")) {
            Menu {
              Button(tr("Settings", "设置")) { settings = true }
              Button(tr("Clear conversation", "清空对话"), role: .destructive) { clearing = true }
                .disabled(busy)
            } label: {
              Image(systemName: "ellipsis").iconButton()
            }.accessibilityLabel(tr("Agent menu", "对话菜单"))
          }
          if session.context == nil { CourseLink(input: session.input) }
          if Vault.get("DeepSeek").isEmpty {
            Button {
              settings = true
            } label: {
              Line(
                icon: "key", title: tr("Connect DeepSeek", "连接 DeepSeek"),
                detail: tr("Use your own key in Settings", "在设置中填写个人密钥")
              ).panel(.butter)
            }.buttonStyle(.plain)
          }
          if s.data.messages.isEmpty {
            HStack(spacing: 12) {
              Image(systemName: "book.pages").font(.title2).foregroundStyle(Color.sea).frame(
                width: 50, height: 50
              ).background(Color.mist, in: Circle())
              VStack(alignment: .leading, spacing: 5) {
                Text(
                  s.data.plan.interest.isEmpty ? tr("Your interests", "兴趣话题") : s.data.plan.interest
                ).font(.headline)
                Text(tr("Level ", "水平 ") + s.data.plan.level).font(.caption)
              }
              Spacer()
              Button(tr("Edit", "编辑")) { settings = true }.frame(minHeight: 44)
            }.panel(.lilac)
            Text(tr("What would you like to practise?", "今天想练什么？")).font(.book(.title)).padding(
              .vertical, 8)
            ForEach(shortcuts.indices, id: \.self) { i in
              Button {
                session.input = shortcuts[i].2
                focused = true
              } label: {
                HStack(spacing: 14) {
                  Image(systemName: shortcuts[i].0).foregroundStyle(Color.sea).frame(
                    width: 42, height: 42
                  ).background([Color.mist, .apricot, .lilac, .butter][i], in: Circle())
                  Text(shortcuts[i].1).font(.headline)
                  Spacer()
                  Image(systemName: "arrow.up.left").foregroundStyle(.secondary)
                }.frame(minHeight: 52).contentShape(Rectangle())
              }.buttonStyle(.plain)
            }
          }
          ForEach(s.data.messages) { m in
            VStack(alignment: .leading, spacing: 8) {
              if let c = m.context { Label(c, systemImage: "paperclip").font(.caption) }
              Text(m.text).textSelection(.enabled).lineSpacing(4)
              References(sources: m.sources ?? [])
            }.padding(m.user ? 15 : 4).background(
              m.user ? Color.foam : Color.clear, in: RoundedRectangle(cornerRadius: 18)
            ).frame(maxWidth: .infinity, alignment: m.user ? .trailing : .leading)
          }
          if busy {
            HStack {
              ProgressView()
              Text(session.status).font(.subheadline)
            }
          }
          if !session.failure.isEmpty || (s.data.messages.last?.user == true && !busy) {
            VStack(alignment: .leading, spacing: 8) {
              Text(session.failure.isEmpty ? tr("Response interrupted.", "回复中断。") : session.failure)
                .font(.subheadline)
              HStack {
                Button(tr("Retry", "重试")) {
                  if session.input.clean.isEmpty {
                    session.input = s.data.messages.last(where: { $0.user })?.text ?? ""
                  }
                  session.send(s)
                }
                Spacer()
                Button(tr("Settings", "设置")) { settings = true }
              }
            }.panel(.butter)
          }
          if let u = s.data.undo, s.data.lastApplied != nil, s.data.pending == nil {
            VStack(alignment: .leading, spacing: 10) {
              Label(tr("Changes saved", "已保存修改"), systemImage: "checkmark.circle.fill").font(
                .headline)
              let words = u.ids.compactMap { s.index[$0] }.filter { $0.kind == .word }
              if !words.isEmpty {
                Button(tr("Practise this list", "练这组词")) {
                  s.startRound(words.map { TaskCard(item: $0, mode: .meaning) })
                }.buttonStyle(Primary())
              }
              ForEach(u.ids, id: \.self) { id in
                if let m = s.index[id] {
                  NavigationLink {
                    MaterialView(item: m)
                  } label: {
                    Line(icon: m.kind.icon, title: m.title, detail: m.kind.label)
                  }.accessibilityIdentifier("result-" + m.kind.rawValue)
                }
              }
              if u.ids.isEmpty { Text(planSummary(s.data.plan)) }
              if u.revision == s.data.revision {
                Button(tr("Undo changes", "撤销修改")) { s.undo() }.accessibilityIdentifier("undo")
                  .frame(minHeight: 44)
              } else {
                Text(tr("Undo is unavailable after further study or edits.", "已产生新的学习记录或编辑，无法撤销。"))
                  .font(.footnote).foregroundStyle(.secondary)
              }
            }.panel()
          }
          if let draft = s.data.pending {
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
          Color.clear.frame(height: 1).id("bottom")
        }.padding(.horizontal, 20)
      }.scrollDismissesKeyboard(.interactively)
        .onChange(of: s.data.lastApplied) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        .onChange(of: s.data.messages.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        .onChange(of: session.status) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        .onAppear { if !s.data.messages.isEmpty { proxy.scrollTo("bottom", anchor: .bottom) } }
    }.navigationDestination(isPresented: $planning) { CourseHub(seed: session.input) }.canvas()
      .safeAreaInset(edge: .bottom) { composer }
      .sheet(isPresented: $settings) { Settings() }
      .sheet(isPresented: $preview) { if let b = s.data.pending { PreviewChanges(batch: b) } }
      .confirmationDialog(
        tr("Clear conversation and pending draft?", "清空对话和待确认的草稿？"), isPresented: $clearing
      ) {
        Button(tr("Clear", "清空"), role: .destructive) {
          var a = s.data
          a.messages = []
          a.pending = nil
          if s.save(a) {
            session.context = nil
            session.shareReviews = false
            session.failure = ""
            session.input = ""
            session.keywords = ""
            session.search = false
          }
        }
      }
  }
  var composer: some View {
    VStack(alignment: .leading, spacing: 6) {
      if session.input.count > 6000 {
        Text(tr("Limit: 6,000 characters.", "输入上限为 6000 个字符。")).font(.caption).foregroundStyle(.red)
      }
      if let m = session.context {
        HStack {
          Label(m.title, systemImage: "paperclip").lineLimit(1)
          Spacer()
          Button {
            session.context = nil
          } label: {
            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
          }.accessibilityIdentifier("remove-context").accessibilityLabel(
            tr("Remove reference", "移除引用"))
        }.font(.footnote)
      }
      if session.shareReviews {
        Text(tr("This request can use up to 10 review words.", "本次允许使用最多 10 个复习词。")).font(.caption)
      }
      if session.search {
        Text(
          tr(
            "Exa uses a topic from this message or your keywords below.",
            "Exa 仅搜索本条消息中的话题或下方指定的关键词。")
        ).font(.caption).foregroundStyle(.secondary)
        TextField(tr("Optional search keywords", "指定搜索关键词（可选）"), text: $session.keywords).font(
          .subheadline
        ).padding(10).background(Color.foam, in: RoundedRectangle(cornerRadius: 12))
          .accessibilityIdentifier("keywords")
      }
      HStack(alignment: .bottom, spacing: 9) {
        Button {
          session.shareReviews.toggle()
        } label: {
          Image(
            systemName: session.shareReviews ? "checkmark.rectangle.stack.fill" : "rectangle.stack"
          ).frame(width: 44, height: 44).background(
            session.shareReviews ? Color.leaf : Color.sheet, in: Circle())
        }.accessibilityLabel(tr("Share review words once", "本次分享复习词")).accessibilityValue(
          session.shareReviews ? tr("On", "开启") : tr("Off", "关闭")
        ).disabled(busy)
        Button {
          session.search.toggle()
        } label: {
          Image(systemName: "globe").frame(width: 44, height: 44).foregroundStyle(
            session.search ? Color.white : .sea
          ).background(session.search ? Color.navy : .foam, in: Circle())
        }.accessibilityLabel(tr("Search with Exa", "联网搜索")).accessibilityIdentifier("search")
          .disabled(busy)
        TextField(tr("Ask or change a lesson…", "提问或修改材料…"), text: $session.input, axis: .vertical)
          .lineLimit(1...4).focused($focused).padding(.vertical, 11).accessibilityIdentifier(
            "message")
        Button {
          if busy {
            session.stop()
          } else {
            focused = false
            let request = session.input.key
            if session.context == nil && !session.search && !session.shareReviews && s.course == nil
              && [
                "帮我排课", "学习计划", "周计划", "课程安排", "study plan", "learning plan", "course plan",
                "plan my week",
              ].contains(where: request.contains)
            {
              planning = true
            } else {
              session.send(s)
            }
          }
        } label: {
          Image(systemName: busy ? "stop.fill" : "arrow.up").bold().frame(width: 44, height: 44)
            .foregroundStyle(Color.navy).background(Color.leaf, in: Circle())
        }.accessibilityLabel(busy ? tr("Stop", "停止") : tr("Send", "发送")).accessibilityIdentifier(
          "send"
        ).disabled(
          !busy
            && (session.input.clean.isEmpty || session.input.count > 6000 || s.data.pending != nil))
      }
    }.padding(12).background(Color.sheet, in: RoundedRectangle(cornerRadius: 24)).padding(
      .horizontal, 12
    ).padding(.vertical, 8).background(Color.paper)
  }
}
func planSummary(_ p: Plan) -> String {
  [
    p.level, tr(p.total == 1 ? "1 word" : "\(p.total) words", "\(p.total) 个词"),
    p.end.isEmpty ? tr("\(p.daily) per day", "每天 \(p.daily) 个词") : p.end, p.interest, p.goal,
  ].filter { !$0.isEmpty }.joined(separator: ", ")
}
struct PreviewChanges: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let batch: Batch
  func detail(_ m: Material) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(m.title).font(.book())
      Text(m.body).font(.system(.body, design: .serif)).lineSpacing(5)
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
          if batch.revision != s.data.revision {
            Text(
              tr(
                "New study activity since this draft. Discard it and ask again.",
                "生成草稿后有新的学习记录，请放弃草稿并重新生成。")
            ).panel(.butter)
          }
          if let p = batch.plan {
            VStack(alignment: .leading, spacing: 10) {
              Text(planSummary(s.data.plan)).foregroundStyle(.secondary)
              Image(systemName: "arrow.down")
              Text(planSummary(p)).bold()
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
              if s.save(a) { dismiss() }
            }.buttonStyle(Primary(light: true))
            Button(tr("Apply", "应用")) { if s.apply(batch, fromAgent: true) { dismiss() } }
              .buttonStyle(Primary()).accessibilityIdentifier("apply").disabled(
                batch.revision != s.data.revision)
          }.padding().background(.regularMaterial)
        }
    }.modifier(ErrorPresenter())
  }
}
