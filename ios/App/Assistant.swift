import SwiftUI

struct Ask: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  let item: Material
  var body: some View {
    NavigationStack {
      Assistant(session: s.agent).toolbar {
        ToolbarItem(placement: .cancellationAction) { Close() }
      }
    }
    .onAppear {
      audio.stop()
      s.agent.context = item
    }.modifier(ErrorPresenter())
  }
}
struct Assistant: View {
  @EnvironmentObject var s: Store
  @ObservedObject var session: AgentSession
  @State var settings = false
  @State var clearing = false
  @State var preview = false
  @FocusState var focused: Bool
  var busy: Bool { !session.status.isEmpty }
  var shortcuts: [(String, String, String)] {
    [
      (
        "textformat.abc", tr("Build a word list", "创建词库"),
        tr("Teach me five phrases for a product demo with examples.", "帮我整理五个产品演示常用的表达，带上例句。")
      ),
      (
        "headphones", tr("Create listening practice", "生成听力练习"),
        tr(
          "Make a short listening lesson about ordering coffee, with three questions.",
          "生成一段英文点咖啡的听力练习，配三道题。")
      ),
      (
        "book", tr("Write a reading lesson", "生成阅读练习"),
        tr(
          "Create a reading lesson about a topic I enjoy. Ask me what I like first.",
          "按我的兴趣生成阅读练习，先问我喜欢什么话题。")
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
          PageHeader(tr("Study Agent", "学习 Agent"), "DeepSeek · Exa") {
            Menu {
              Button(tr("Settings", "设置")) { settings = true }
              Button(tr("Clear conversation", "清空对话"), role: .destructive) { clearing = true }
                .disabled(busy)
            } label: {
              Image(systemName: "ellipsis").iconButton()
            }.accessibilityLabel(tr("Agent menu", "对话菜单"))
          }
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
            Text(tr("What would you like to practise?", "今天想练什么？")).font(.book(.title)).padding(
              .vertical, 8)
            ForEach(shortcuts.indices, id: \.self) { i in
              Button {
                session.input = shortcuts[i].2
                focused = true
              } label: {
                Line(icon: shortcuts[i].0, title: shortcuts[i].1, detail: "").panel()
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
                detail: tr(
                  "\(draft.items.count) materials · Not applied", "\(draft.items.count) 条材料，尚未应用")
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
    }.canvas().safeAreaInset(edge: .bottom) { composer }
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
            Image(systemName: "xmark.circle.fill")
          }
        }.font(.footnote)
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
            session.send(s)
          }
        } label: {
          Image(systemName: busy ? "stop.fill" : "arrow.up").bold().frame(width: 44, height: 44)
            .foregroundStyle(Color.white).background(Color.navy, in: Circle())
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
    p.level, tr("\(p.total) words", "\(p.total) 个词"),
    p.end.isEmpty ? tr("\(p.daily) per day", "每天 \(p.daily) 个词") : p.end, p.interest, p.goal,
  ].filter { !$0.isEmpty }.joined(separator: " · ")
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
      if let words = m.words { Text(words.joined(separator: " · ")).font(.caption.bold()) }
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
                (s.index[m.id] == nil ? tr("Add", "新增") : tr("Update", "修改")) + " · " + m.kind.label
              ).foregroundStyle(Color.sea).font(.caption.bold())
              detail(m)
            }.panel()
          }
        }.padding()
      }.canvas().navigationTitle(tr("Review changes", "查看修改")).navigationBarTitleDisplayMode(
        .inline
      ).toolbar { Close() }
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
