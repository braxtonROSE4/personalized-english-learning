import SwiftUI

struct Ask: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  let item: Material?
  var question: String = ""
  @State private var presentation: UUID?
  var body: some View {
    NavigationStack {
      if presentation != nil { Assistant(session: s.agent) }
    }
    .onAppear {
      guard presentation == nil else { return }
      audio.stop()
      presentation = s.agent.beginAsk(item, question: question, in: s.data)
    }.onDisappear {
      if let presentation { s.agent.endAsk(presentation, in: s.data.askID) }
      presentation = nil
    }.interactiveDismissDisabled().modifier(ErrorPresenter())
  }
}

extension Assistant {
  @ViewBuilder var passageSuggestions: some View {
    if let passage = session.passage, session.context?.id == passage.id,
      session.input.isEmpty, !busy, s.data.pending == nil, session.failure.isEmpty
    {
      VStack(spacing: 0) {
        hint(tr("Explain the main idea with a quote.", "帮我引用原文，解释这篇文章的主旨。"),
             id: "passage-explain")
        Divider()
        hint(tr("Ask me one question. Keep the answer hidden.", "根据原文问我一道理解题，先别告诉我答案。"),
             id: "passage-quiz")
      }
    }
  }

  var interruptedRequest: some View {
    let last = session.visibleMessages(s.data).last
    let privateTurn = session.passage != nil || last?.passageID != nil
    return VStack(alignment: .leading, spacing: 8) {
      Text(session.failure.isEmpty ? tr("Response interrupted.", "回复中断。") : session.failure)
        .font(.subheadline)
      HStack {
        if privateTurn {
          if let last, last.user, last.passageID == session.passage?.id, session.input.isEmpty {
            Button(tr("Restore question", "恢复提问")) {
              session.input = last.text
              focused = true
            }.accessibilityIdentifier("passage-restore")
          }
        } else {
          Button(tr("Retry", "重试")) {
            if session.input.clean.isEmpty, let last, last.user { session.input = last.text }
            session.send(s)
          }
        }
        Spacer()
        Button(tr("Settings", "设置")) { settings = true }
      }
    }.panel(.butter)
  }

  var composer: some View {
    VStack(alignment: .leading, spacing: 6) {
      if session.input.count > 6000 {
        Text(tr("Limit: 6,000 characters.", "输入上限为 6000 个字符。")).font(.caption).foregroundStyle(.red)
      }
      if let m = session.context {
        HStack {
          Label(m.title, systemImage: "paperclip").lineLimit(1)
          if m.kind != .word {
            Button(tr("Make easier", "降低难度")) {
              guard session.input.isEmpty else { return }
              session.input = tr("Simplify this lesson for me.", "这篇太难了，帮我降低难度。")
              focused = true
            }.frame(minHeight: 44).layoutPriority(1).disabled(busy || !session.input.isEmpty)
              .accessibilityIdentifier("easier")
          }
          Spacer()
          Button {
            session.context = nil
          } label: {
            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
          }.accessibilityIdentifier("remove-context").accessibilityLabel(
            tr("Remove reference", "移除引用"))
        }.font(.footnote)
        if session.passage != nil {
          if session.quotedReplyID != nil {
            Button {
              session.quotedReplyID = nil
            } label: {
              HStack {
                Text(tr("This message includes Ink’s last reply.", "本次附上 Ink 的上条回复。"))
                Spacer()
                Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
              }.font(.footnote).padding(.leading, 8)
            }.accessibilityLabel(tr("Remove Ink’s last reply", "移除 Ink 上条回复"))
              .accessibilityIdentifier("passage-remove-reply")
          } else {
            Text(tr("DeepSeek gets the text once, without past messages.",
                    "本次向 DeepSeek 发送原文，不附带历史消息。"))
              .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
          }
        }
      } else if let passage = session.passage, !busy {
        let reply = session.availableReply(in: s.data)
        Button {
          session.attachPassage(in: s.data, including: reply?.id)
        } label: {
          HStack {
            Label(reply == nil ? tr("Attach text once", "本次引用原文")
                  : tr("Attach text and Ink’s last reply", "本次附上原文和 Ink 上条回复"),
                  systemImage: "paperclip")
              .font(.subheadline.weight(.medium)).layoutPriority(1)
            if reply == nil {
              Text(passage.title).lineLimit(1).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
          }.padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.sea).accessibilityIdentifier("passage-attach")
      }
      if session.shareReviews {
        Text(tr("This request can use up to 10 review words.", "本次允许使用最多 10 个复习词。")).font(.caption)
      }
      if expanded || session.shareReviews {
        HStack(spacing: 9) {
          Button {
            session.shareReviews.toggle()
          } label: {
            Image(
              systemName: session.shareReviews
                ? "checkmark.rectangle.stack.fill" : "rectangle.stack"
            ).frame(width: 44, height: 44).background(
              session.shareReviews ? Color.leaf : Color.sheet, in: Circle())
          }.accessibilityLabel(tr("Share review words once", "本次分享复习词")).accessibilityValue(
            session.shareReviews ? tr("On", "开启") : tr("Off", "关闭")
          ).disabled(busy)
          Text(tr("Include review words", "带上复习词")).font(.caption).foregroundStyle(
            .secondary)
          Spacer(minLength: 0)
        }
      }
      HStack(alignment: .bottom, spacing: 6) {
        Button {
          expanded.toggle()
        } label: {
          Image(systemName: expanded ? "minus" : "plus").font(.title3).frame(width: 44, height: 44)
        }.accessibilityLabel(tr("Message tools", "消息工具")).accessibilityIdentifier("agent-tools")
        TextField(tr("Ask Ink…", "问问 Ink…"), text: $session.input, axis: .vertical)
          .lineLimit(1...4).focused($focused).padding(.vertical, 11).accessibilityIdentifier(
            "message")
        Button {
          if busy {
            session.stop()
          } else {
            focused = false
            expanded = false
            let request = session.input.key
            if session.passage == nil && session.context == nil && !session.search && !session.shareReviews
              && InkIntent.course(request)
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
    }.padding(7).foregroundStyle(Color.ink).background(
      Color.sheet, in: RoundedRectangle(cornerRadius: 30)
    )
    .overlay(RoundedRectangle(cornerRadius: 30).strokeBorder(Color.ink.opacity(0.09)))
    .shadow(color: .black.opacity(0.055), radius: 8, y: 3)
    .padding(.horizontal, 16).padding(.vertical, 9).background(Color.paper)
  }
}

struct ConversationList: View {
  @EnvironmentObject private var s: Store
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var session: AgentSession
  @State private var query = ""
  @State private var editing: AskConversation?
  @State private var title = ""
  @State private var removing: AskConversation?
  @State private var leavingDraft: String?
  private var blocked: Bool { !session.status.isEmpty || s.data.pending != nil }
  private func preview(_ chat: AskConversation) -> String {
    let match = chat.messages.last { $0.text.localizedCaseInsensitiveContains(query.clean) }
    let last = (query.clean.isEmpty ? nil : match) ?? chat.messages.last
    return last?.text.replacingOccurrences(of: "\n", with: " ") ?? ""
  }
  private func row(_ chat: AskConversation) -> some View {
    let current = chat.id == s.data.askID
    return HStack(spacing: 0) {
      Button {
        if !current && session.needsDiscardConfirmation(in: s.data) {
          leavingDraft = chat.id
        } else if current || s.openAsk(chat.id) { dismiss() }
      } label: {
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            if current {
              Text(tr("Current", "当前")).font(.caption.weight(.semibold)).foregroundStyle(WordField.blue)
            }
            if let date = chat.updated {
              Text(date, format: .dateTime.month().day().hour().minute())
                .font(.caption).foregroundStyle(WordField.muted)
            }
          }
          Text(chat.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
          let snippet = preview(chat)
          if !snippet.isEmpty && snippet != chat.name {
            Text(snippet).lineLimit(2).font(.subheadline).foregroundStyle(WordField.muted)
              .multilineTextAlignment(.leading).lineSpacing(2)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(.plain).disabled(!current && blocked)
        .accessibilityIdentifier(current ? "history-current" : "history-open")
      Menu {
        Button {
          editing = chat
          title = chat.name
        } label: { Label(tr("Rename", "重命名"), systemImage: "pencil") }
        Button(role: .destructive) {
          removing = chat
        } label: { Label(tr("Delete", "删除"), systemImage: "trash") }
          .disabled(current && blocked)
      } label: {
        Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
      }.accessibilityLabel(tr("Options", "会话选项")).accessibilityIdentifier("history-options")
    }.padding(.trailing, -9).studyPaper(current ? WordField.wash : .sheet)
  }

  var body: some View {
    let chats = s.data.conversations.filter { chat in
      query.clean.isEmpty || chat.name.localizedCaseInsensitiveContains(query.clean)
        || chat.messages.contains { $0.text.localizedCaseInsensitiveContains(query.clean) }
    }
    NavigationStack {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 12) {
          if blocked {
            Text(s.data.pending != nil
              ? tr("Review or discard the proposed changes before switching.", "请先确认或放弃当前的修改，再切换会话。")
              : tr("Wait for the reply or stop it before switching.", "请等回复结束，或停止生成后再切换会话。"))
              .font(.subheadline).foregroundStyle(WordField.muted).padding(.horizontal, 8)
          }
          if chats.isEmpty {
            if query.clean.isEmpty {
              ContentUnavailableView(tr("No conversations yet", "还没有会话"),
                systemImage: "bubble.left.and.bubble.right",
                description: Text(tr("Your conversations with Ink are saved on this device.", "你和 Ink 的会话会保存在这台设备上。")))
            } else { ContentUnavailableView.search(text: query) }
          }
          ForEach(chats) { chat in row(chat) }
        }.padding(.horizontal, 18).padding(.vertical, 10)
      }.canvas().scrollDismissesKeyboard(.immediately)
        .navigationTitle(tr("History", "会话历史")).navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
          prompt: tr("Search conversations", "搜索标题或对话内容"))
        .toolbar { Close() }
        .safeAreaInset(edge: .bottom) {
          Button {
            if session.needsDiscardConfirmation(in: s.data) {
              leavingDraft = ""
            } else if s.openAsk() { dismiss() }
          } label: {
            Label(tr("New chat", "新建会话"), systemImage: "square.and.pencil")
          }.buttonStyle(Primary()).disabled(blocked)
            .accessibilityIdentifier("history-new")
            .padding(.horizontal, 20).padding(.vertical, 10).background(Color.paper)
        }
        .confirmationDialog(tr("Discard all unsent drafts in this chat?", "放弃当前会话中所有未发送的草稿？"),
          isPresented: Binding(get: { leavingDraft != nil }, set: { if !$0 { leavingDraft = nil } }),
          titleVisibility: .visible, presenting: leavingDraft) { id in
          Button(tr("Discard and switch", "放弃并切换"), role: .destructive) {
            if s.openAsk(id.isEmpty ? nil : id) { dismiss() }
          }
          Button(tr("Cancel", "取消"), role: .cancel) {}
        }
        .alert(tr("Rename", "重命名"), isPresented: Binding(
          get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { chat in
          TextField(tr("Title", "会话标题"), text: $title)
          Button(tr("Save", "保存")) { s.renameAsk(chat.id, to: title) }.disabled(title.clean.isEmpty)
          Button(tr("Cancel", "取消"), role: .cancel) {}
        }
        .confirmationDialog(tr("Delete this conversation?", "删除这段会话？"),
          isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
          titleVisibility: .visible, presenting: removing) { chat in
          Button(tr("Delete", "删除"), role: .destructive) { s.deleteAsk(chat.id) }
          Button(tr("Cancel", "取消"), role: .cancel) {}
        } message: { _ in
          Text(tr("This cannot be undone. Your study plan and progress will stay intact.",
                  "删除后无法恢复。学习计划和进度会保留。"))
        }
    }.presentationDragIndicator(.visible)
  }
}
