import AVFoundation
import SwiftUI

extension Store {
  func openTutor(_ request: String = "", search: String? = nil) {
    guard agent.status.isEmpty else {
      openAgent()
      return
    }
    agent.scope = UUID()
    agent.context = nil
    agent.search = search != nil
    agent.keywords = search ?? ""
    agent.shareReviews = false
    agent.input = request
    openAgent()
  }
}
struct TutorBar: View {
  @EnvironmentObject var s: Store
  var request = ""
  var label: String = tr("What would you like to learn?", "今天想学什么？")
  var body: some View {
    Button {
      s.openTutor(request)
    } label: {
      HStack(spacing: 12) {
        AgentOrb().frame(width: 42, height: 42).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(label).font(.headline)
          Text(
            s.data.plan.interest.isEmpty
              ? tr("Ask Ink", "问 Ink")
              : s.data.plan.level + "   ·   " + s.data.plan.interest
          ).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
        }
        Spacer(minLength: 4)
        Image(systemName: "chevron.right").font(.subheadline).foregroundStyle(Color.sea).frame(
          width: 32, height: 32)
      }.padding(.horizontal, 15).padding(.vertical, 14).foregroundStyle(Color.ink)
        .multilineTextAlignment(.leading).background(
          Color.mist, in: RoundedRectangle(cornerRadius: 19))
    }.buttonStyle(.plain).accessibilityIdentifier("ask-tutor")
  }
}
struct LessonQueue: View {
  @EnvironmentObject var s: Store
  var body: some View {
    if !s.encountered.isEmpty {
      Button {
        s.startRound(Array(s.encountered.prefix(s.newSlots)))
      } label: {
        Line(
          icon: "bookmark.fill",
          title: tr(
            "From your lessons · \(s.encountered.count)", "读听和纠错待练 · \(s.encountered.count)"),
          detail: s.encountered.prefix(4).map { $0.item.title }.joined(separator: "  ·  ")
        ).panel(.apricot)
      }.buttonStyle(.plain).disabled(s.newSlots == 0).accessibilityIdentifier("encountered")
    }
    if let drill = s.learner.drills.first {
      DrillLink(drill: drill)
      if s.learner.drills.count > 1 {
        DisclosureGroup(tr("Previous situations", "之前的场景")) {
          ForEach(s.learner.drills.dropFirst()) { d in DrillLink(drill: d) }
        }.panel()
      }
    }
  }
}
struct DrillLink: View {
  @EnvironmentObject var s: Store
  let drill: Situation
  var body: some View {
    NavigationLink {
      DrillView(id: drill.id)
    } label: {
      Line(
        icon: "waveform", title: drill.topic,
        detail: drill.passed
          ? tr("Completed · Review answer", "已完成，查看回答")
          : drill.nextDate.map {
            $0 <= s.today ? tr("Recall now", "换场景复测") : tr("Recall · ", "复测 · ") + $0
          } ?? tr("Listen and respond", "听情境，开口回答")
      ).panel(.lilac)
    }.buttonStyle(.plain).accessibilityIdentifier("open-drill")
  }
}
struct DrillView: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  @Environment(\.scenePhase) var phase
  @StateObject var note = VoiceNote()
  @State var text = ""
  @FocusState private var typing: Bool

  @State var pending: Task<Void, Never>?
  @State var error = ""
  let id: UUID
  var body: some View {
    ScrollView {
      if let d = s.learner.drills.first(where: { $0.id == id }) {
        let retest = d.nextDate.map { $0 <= s.today } == true && !d.passed
        let question = retest ? d.next : (d.history?.last?.cue ?? d.cue)
        VStack(alignment: .leading, spacing: 16) {
          SpeakingScene(
            photo: PhotoPlate(topic: d.topic, context: question),
            tag: retest ? tr("New situation", "换场景复测") : tr("Speaking", "口语"))
          Text(d.topic).font(.editorial(30, relativeTo: .title))
          Text(tr("Fictional practice · AI-generated", "模拟练习 · 由 AI 生成")).font(.caption)
            .foregroundStyle(.secondary)
          Button {
            audio.play(question)
          } label: {
            Label(tr("Listen to your partner", "听对方说"), systemImage: "waveform")
          }.buttonStyle(Primary()).accessibilityIdentifier("drill-listen")
          Text(question).font(.book()).panel(.mist)
          if d.response == nil || retest {
            Button {
              audio.stop()
              if note.recording {
                note.finish()
              } else {
                text = ""
                note.start()
              }
            } label: {
              RecordPrompt(note: note)
            }.buttonStyle(.plain).accessibilityIdentifier("drill-record").disabled(
              note.working || pending != nil)
            if note.working { ProgressView() }
            if note.clip != nil {
              HStack {
                Button(tr("Play back", "试听")) { note.play() }
                Spacer()
                Button(tr("Delete", "删除")) {
                  text = ""
                  note.reset()
                }
              }.frame(minHeight: 44)
            }
            if !note.message.isEmpty { Text(note.message).font(.footnote) }
            TextField(tr("Type or check transcript", "打字或核对转写"), text: $text, axis: .vertical)
              .focused($typing).lineLimit(3...8).panel().accessibilityIdentifier("drill-answer")
            if !error.isEmpty { Text(error).panel(.butter) }
            if pending != nil {
              Button(tr("Stop", "停止")) {
                pending?.cancel()
                pending = nil
              }.frame(minHeight: 44)
            } else {
              Button(tr("Check my answer", "核对回答")) { submit(d, question, retest) }.buttonStyle(
                Primary()
              ).disabled(text.clean.isEmpty || text.count > 1500 || note.recording || note.working)
                .accessibilityIdentifier("drill-submit")
              Text(
                tr(
                  "DeepSeek checks your text and this cue. No audio is sent. Independent voice answers complete a voice recall.",
                  "DeepSeek 只核对回答文字和本题情境，不发送录音。口语复测需要独立开口。")
              ).font(.footnote)
            }
          } else if let a = d.feedback {
            SpeakingComparison(
              mode: d.mode?.label ?? tr("Your answer", "你的回答"), answer: d.response ?? "", advice: a)
            if (d.history?.count ?? 0) < 2 && d.example.key != a.suggestion.key {
              Text(d.example).panel()
            }
            if let history = d.history, history.count > 1 {
              DisclosureGroup(tr("Earlier answers", "过去的回答")) {
                ForEach(history.dropLast().indices, id: \.self) { i in
                  Text(
                    history[i].date + " · " + history[i].mode.label + "\n" + history[i].cue + "\n"
                      + history[i].answer
                  ).panel()
                }
              }
            }
            if let next = d.nextDate {
              Text(tr("New situation · ", "换场景复测 · ") + next)
            } else if d.passed {
              Label(tr("Recall complete", "复测已完成"), systemImage: "checkmark.circle")
            } else {
              Button(tr("Practise tomorrow", "明天换场景练习")) {
                s.edit { db in
                  if let i = db.learner?.drills.firstIndex(where: { $0.id == id }) {
                    db.learner?.drills[i].nextDate = Day.add(s.today, 1)
                  }
                }
              }.buttonStyle(Primary())
            }
          }
        }.padding(20)
      }
    }.scrollDismissesKeyboard(.interactively).canvas().toolbar(.hidden, for: .tabBar)
      .toolbar {
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button(tr("Done", "完成")) { typing = false }
        }
      }
      .onChange(of: note.transcript) { _, t in if !t.isEmpty { text = t } }
      .onDisappear {
        pending?.cancel()
        note.reset()
        audio.stop()
      }
      .onChange(of: phase) { _, p in
        if p == .background || p == .inactive && note.recording { note.reset(keepTranscript: true) }
      }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification))
    { _ in if note.recording { note.reset() } }
  }
  func submit(_ d: Situation, _ question: String, _ retest: Bool) {
    typing = false
    let answer = text.clean
    let mode = VoiceNote.mode(answer, note.transcript)
    let date = s.today
    guard pending == nil else { return }
    error = ""
    pending = Task {
      defer { if !Task.isCancelled { pending = nil } }
      do {
        let reply: Advice = try await s.tutor.ask(
          "Speaking practice",
          "Check whether the English response fits this fictional cue. Accept appropriate concise callouts. Never evaluate pronunciation. Return JSON {\"result\":\"clear\",\"suggestion\":\"natural English reply\",\"reason\":\"简短中文依据\",\"followUp\":\"another situation\"}. result must be clear, style, grammar or meaning.",
          ["question": question, "answer": answer]
        ) { $0.valid }
        try Task.checkCancellation()
        guard date == s.today, let index = s.learner.drills.firstIndex(of: d) else {
          error = tr("The session changed. Retry.", "练习有变化，请重试。")
          return
        }
        var updated = d
        updated.voiceOnly = d.voiceOnly ?? (mode != .typed)
        updated.history =
          (d.history ?? []) + [
            ResponseRecord(cue: question, answer: answer, date: date, mode: mode, feedback: reply)
          ]
        updated.date = date
        updated.response = answer
        updated.mode = mode
        updated.feedback = reply
        if retest {
          updated.passed =
            reply.pass && mode != .corrected && (updated.voiceOnly != true || mode == .voice)
          updated.nextDate = updated.passed ? nil : Day.add(date, 1)
          if !updated.passed && reply.followUp.clean != "" { updated.next = reply.followUp }
        }
        if s.edit({ $0.learner?.drills[index] = updated }) {
          text = ""
          note.reset()
        }
      } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
  }
}

struct StudyDesk: View {
  @EnvironmentObject var s: Store
  @ObservedObject var session: AgentSession
  @FocusState.Binding var focused: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      let topic =
        s.data.plan.interest.clean.isEmpty
        ? (s.dailySource.isEmpty ? tr("Everyday English", "日常英语") : s.sourceCaption)
        : s.data.plan.interest
      VStack(alignment: .leading, spacing: 9) {
        Text(tr("Your focus", "当前重点") + "   ·   " + s.data.plan.level)
          .font(.subheadline.weight(.medium)).foregroundStyle(Color.sea)
        Text(topic).font(.editorial(27, relativeTo: .title2))
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 80).padding(18)
        .frame(minHeight: 112).background { PhotoPlate(topic: topic, context: "", softened: true) }
        .clipShape(RoundedRectangle(cornerRadius: 20))
      Text(s.todayReceipt).font(.subheadline).lineSpacing(3).foregroundStyle(.secondary)
    }
    Text(tr("What should we change?", "想调整什么？")).font(.book(.title2))
    let examples = [
      (
        "flag.checkered", tr("Switch my vocabulary", "换一组新词"),
        tr("I want to learn F1 vocabulary.", "我想学 F1 的词。")
      ),
      (
        "calendar", tr("Mix two lists", "按比例搭配词库"),
        tr(
          "For two weeks, 70% F1 vocabulary and 30% IELTS, then go back to IELTS.",
          "接下来两周，七成 F1 词汇，三成雅思，然后回到雅思。")
      ),
      (
        "clock", tr("Shorten today’s plan", "压缩今天的安排"),
        tr("I only have 10 minutes today.", "今天只有 10 分钟。")
      ),
      (
        "waveform", tr("Practise a real conversation", "练具体场景"),
        tr(
          "Teach me voice callouts for my Call of Duty teammates next week.",
          "下周要和《使命召唤》的队友语音，教我怎么报点。")
      ),
      (
        "newspaper", tr("Learn from the news", "用新闻练阅读"),
        tr("Create a reading lesson from the latest news about ", "根据最近的新闻写一篇阅读，主题是 ")
          + (s.data.plan.interest.isEmpty ? tr("the Lakers", "湖人") : s.data.plan.interest)
      ),
    ]
    VStack(spacing: 9) {
      ForEach(examples.indices, id: \.self) { i in
        if i > 0 { Divider() }
        Button {
          session.input = examples[i].2
          session.search = false
          session.keywords = ""
          focused = true
        } label: {
          HStack(spacing: 12) {
            Image(systemName: examples[i].0).font(.title3).frame(width: 44, height: 44).background(
              [Color.apricot, .lilac, .butter, .mist, .foam][i],
              in: RoundedRectangle(cornerRadius: 14))
            Text(examples[i].1).font(.headline)
            Spacer()
            Image(systemName: "arrow.up.left")
          }.multilineTextAlignment(.leading).foregroundStyle(Color.ink).frame(minHeight: 48)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("idea-\(i)")
      }
    }.panel()
  }
}
struct WordProgress: View {
  @EnvironmentObject var s: Store
  let entry: DictionaryEntry, sentence: String
  @State private var confirmQueue = false
  var body: some View {
    let id = s.terms[entry.word.key] ?? ""
    let known = s.learner.known.contains(id)
    let added = s.learner.encountered.contains(id)
    let trained = s.first[id] != nil
    VStack(spacing: 6) {
      if trained {
        Label(s.weakIDs.contains(id) ? tr("Learning", "学习中") : tr("Studied", "已学"),
              systemImage: "checkmark.circle").frame(minHeight: 44)
      } else if added {
        HStack {
          Label(tr("Queued", "已加入待复习"), systemImage: "checkmark.circle.fill")
          Spacer()
          Button(tr("Undo", "撤销")) { s.unqueue(id) }
            .padding(.horizontal, 16).frame(minHeight: 44).background(Color.sheet, in: Capsule())
            .accessibilityIdentifier("undo-practice")
        }
        Text(s.schedule.cards.contains { $0.item.id == id }
          ? tr("In your next new words. Your daily goal stays the same.", "已排进接下来的新词，今日总量不变。")
          : tr("Saved for a later round of new words.", "已留到后续的新词练习。"))
          .font(.footnote).foregroundStyle(WordField.muted)
      } else {
        Text(known ? tr("Already known", "已标记认识") : s.loadSummary)
          .font(.footnote).foregroundStyle(WordField.muted)
        HStack(spacing: 10) {
          if !known {
            Button(tr("I know it", "我认识")) { s.markWord(entry, sentence: sentence, known: true) }
              .buttonStyle(Primary(light: true)).accessibilityIdentifier("word-status")
          }
          Button {
            if s.intakeFull { confirmQueue = true }
            else { s.markWord(entry, sentence: sentence, known: false) }
          } label: {
            Label(tr("Add to review", "加入待复习"), systemImage: "plus")
              .labelStyle(.titleOnly)
          }.buttonStyle(Primary()).accessibilityIdentifier("add-to-practice")
        }
      }
    }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
      .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.vertical, 9)
      .background(Color.paper)
      .confirmationDialog(tr("You already have \(s.encountered.count) words waiting.", "已有 \(s.encountered.count) 个词待练。"), isPresented:$confirmQueue, titleVisibility:.visible) {
        Button(tr("Queue for later", "加入后续练习")) { s.markWord(entry,sentence:sentence,known:false) }
        Button(tr("Cancel","取消"),role:.cancel) {}
      } message: {Text(tr("This won’t raise your daily goal. Automatic additions are paused.", "每天总量不变，自动加入已暂停。"))}
  }
}
struct FocusDetail: View {
  @State private var confirmStock = false
  @EnvironmentObject var s: Store
  var body: some View {
    if let mix = s.learner.mix(s.today) {
      VStack(alignment: .leading, spacing: 8) {
        Label(s.distribution, systemImage: "chart.pie").font(.subheadline.bold())
        if let date = mix.until {
          Text(tr("Back to ", "恢复 ") + s.listName(mix.fallback) + " · " + date).font(.footnote)
        }
        if s.schedule.cards.isEmpty && !s.extraFocus.isEmpty {
          Button(tr("Extra practice", "加练这组词")) { s.startRound(s.extraFocus) }.frame(minHeight: 44)
        }
        if mix.keepStocked == true {
          if s.refilling { ProgressView(tr("Finding fresh words…", "正在补充新词…")) }
          if !s.refillError.isEmpty {
            Text(s.refillError).font(.footnote)
            Button(tr("Retry", "重试")) { s.restock(retry: true) }.frame(minHeight: 44)
          }
          Button(tr("Stop automatic top-ups", "停止自动补词")) { s.refillConsent(false) }.frame(
            minHeight: 44)
        } else {
          Button(tr("Keep this list stocked", "自动补充这个词表")) { confirmStock = true }.frame(
            minHeight: 44
          ).alert(tr("Add new words when needed?", "词表不足时自动补充？"), isPresented: $confirmStock) {
            Button(tr("Enable", "开启")) { s.refillConsent(true) }
            Button(tr("Cancel", "取消"), role: .cancel) {}
          } message: {
            Text(
              tr(
                "When you open the app, DeepSeek can use your level, the topic \(s.listName(mix.primary)) and up to 60 words on this list to add new words once per day. Uses API credits. Ends when the focus expires or changes.",
                "打开应用时，DeepSeek 可根据你的等级、话题「\(s.listName(mix.primary))」和该词表最近 60 个词补充新词，每天最多成功一次。会使用接口额度。到期或切换重点时停止。"
              ))
          }
        }
        if s.schedule.shortage > 0 || s.extraFocus.isEmpty {
          Button(tr("Find more words", "补充新词")) {
            s.openTutor(
              tr("Add ten more words to the list ", "请给这个词表补充 10 个新词，词表名为 ")
                + s.listName(mix.primary))
          }.frame(minHeight: 44)
        }
      }.panel(.mist)
    }
  }
}
struct TopicLessons: View {
  @EnvironmentObject var s: Store
  @State private var consent = false
  var body: some View {
    let topic = s.data.plan.interest.clean
    if !topic.isEmpty && topic.count <= 120 {
      let enabled = s.learner.watch == topic
      VStack(alignment: .leading, spacing: 8) {
        Text(topic).font(.headline)
        if enabled {
          if s.feedBusy {
            ProgressView(tr("Making today’s lesson…", "正在制作今天的练习…"))
          } else if s.learner.refreshed == s.today {
            Text(
              tr("Today’s lesson is in your library. Undo in Agent.", "今日材料已加入书库，可以在 Agent 中撤销。")
            ).font(.footnote)
          } else {
            if !s.feedError.isEmpty { Text(s.feedError).font(.footnote) }
            Button(tr("Refresh", "刷新")) { s.refreshTopic(retry: true) }.frame(minHeight: 44)
          }
          Button(tr("Stop daily lessons", "停止每日更新")) { s.followDaily(false) }.frame(minHeight: 44)
        } else {
          Text(tr("Practise with a real story about this topic.", "用真实报道练习这个话题。")).font(
            .subheadline)
          HStack {
            Button(tr("Just once", "仅这一次")) {
              s.openTutor(
                tr("Create a reading lesson about ", "生成一篇阅读材料，主题是 ") + topic, search: topic)
            }
            Spacer()
            Button(tr("Daily lessons", "每日更新")) { consent = true }
          }.frame(minHeight: 44)
        }
      }.panel(.mist).alert(tr("Create a daily lesson?", "开启每日更新？"), isPresented: $consent) {
        Button(tr("Enable", "开启")) { s.followDaily(true) }
        Button(tr("Cancel", "取消"), role: .cancel) {}
      } message: {
        Text(
          tr(
            "On opening the app, Exa searches “\(topic)”. DeepSeek uses the results and your level to make a reading or listening lesson once a day. API charges may apply. Changing topic stops updates.",
            "打开 App 时，Exa 会用「\(topic)」搜索。DeepSeek 每天用搜索结果和你的等级制作一篇阅读或听力练习。可能产生接口费用，更换话题后停止。"))
      }
    }
  }
}
