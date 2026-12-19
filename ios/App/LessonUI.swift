import AVFoundation
import SwiftUI

struct PendingAnswer: View {
  @EnvironmentObject var s: Store
  var body: some View {
    if let e = s.course?.pending {
      VStack(alignment: .leading, spacing: 10) {
        Text(e.question).font(.headline)
        Text(e.answer).italic()
        if s.coachJob == nil {
          Button(tr("Retry feedback · API rates apply", "重试评估，按 API 计费")) { s.evaluate(e) }
            .buttonStyle(Primary())
          Button(tr("Skip without a score", "跳过本次评估")) {
            s.adjust { $0.resolve(e, s.today, Date()) }
          }.frame(minHeight: 44)
        }
      }.panel(.butter)
    }
  }
}
struct LessonPage: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  @Environment(\.dismiss) var dismiss
  let id: UUID
  @State var retry = false
  @State var timing = false
  var body: some View {
    ScrollView {
      if let c = s.course, let l = c.current, l.id == id, l.day == s.today, let p = l.packet {
        VStack(alignment: .leading, spacing: 16) {
          HStack(spacing: 5) {
            ForEach(0..<5, id: \.self) { i in
              Capsule().fill(
                i < l.step ? Color.sea : i == l.step ? Color.leaf : Color.secondary.opacity(0.18)
              ).frame(height: 6)
            }
          }
          Text(
            [
              tr("Expressions", "本课表达"), tr("Listen", "听对白"), tr("Read", "读短文"),
              tr("Your turn", "轮到你了"), tr("Follow-up", "追问"), tr("Reflection", "回看"),
            ][l.step]
          ).font(.book(.largeTitle))
          CoachStatus()
          if c.pending != nil {
            PendingAnswer()
          } else {
            switch l.step {
            case 0:
              Text(p.title).font(.book())
              Text(c.plan.success).lineSpacing(4)
              ForEach(p.terms.indices, id: \.self) { i in
                let t = p.terms[i]
                HStack {
                  VStack(alignment: .leading, spacing: 6) {
                    Text(t.english).font(.book(.title3))
                    Text(t.chinese)
                  }
                  Spacer()
                  Button {
                    audio.play(t.english)
                  } label: {
                    Image(systemName: "speaker.wave.2.fill").iconButton()
                  }.accessibilityLabel(tr("Listen", "播放"))
                }.panel([Color.mist, .lilac, .apricot][i % 3])
              }
              advance(l)
            case 1, 2:
              let listening = l.step == 1
              let quiz = listening ? p.listen : p.read
              let result = c.turn(id, listening ? .listen : .read)
              if listening {
                Button {
                  if audio.playing {
                    audio.stop()
                  } else {
                    audio.play(quiz.text)
                    s.adjust { $0.update { $0.heard = true } }
                  }
                } label: {
                  Label(
                    audio.playing ? tr("Stop", "停止") : tr("Play dialogue", "听对白"),
                    systemImage: "waveform")
                }.buttonStyle(Primary()).accessibilityIdentifier("listen-dialogue")
                if !l.transcript && result == nil {
                  Button(tr("Reveal transcript · counts as help", "查看文本，记为使用提示")) {
                    s.adjust { $0.update { $0.transcript = true } }
                  }.frame(minHeight: 44)
                }
              }
              if !listening || l.transcript || result != nil {
                Text(quiz.text).font(.system(.title3, design: .serif)).lineSpacing(6).textSelection(
                  .enabled
                ).panel()
                DisclosureGroup(tr("Expressions", "本课表达")) {
                  ForEach(p.terms, id: \.english) { t in
                    Text(t.english + " · " + t.chinese).padding(.vertical, 6)
                  }
                }
              }
              Text(quiz.question).font(.headline)
              ForEach(quiz.choices.indices, id: \.self) { i in
                let v = quiz.choices[i]
                Button {
                  audio.stop()
                  s.choose(id, i)
                } label: {
                  HStack {
                    Text(v)
                    Spacer()
                    if let result {
                      Image(
                        systemName: i == quiz.answer
                          ? "checkmark.circle.fill" : result.answer == v ? "xmark.circle" : "circle"
                      )
                    }
                  }.multilineTextAlignment(.leading).foregroundStyle(Color.ink).panel(
                    result != nil && i == quiz.answer ? .mist : .sheet)
                }.disabled(result != nil || (listening && !l.heard && !l.transcript))
                  .accessibilityIdentifier("choice-\(i)")
              }
              if let result {
                Text(result.outcome + " · " + quiz.quote).panel(.butter)
                advance(l)
              }
            case 3:
              Text(c.plan.audience + " · " + c.plan.success).font(.subheadline).foregroundStyle(
                .secondary)
              AnswerBox(lesson: id, packet: p, kind: .first, question: p.prompt, hint: l.hint)
            case 4:
              if let e = c.turn(id, .first), let a = e.advice {
                Feedback(e: e)
                AnswerBox(lesson: id, packet: p, kind: .follow, question: a.followUp, hint: l.hint)
              }
            default:
              if let e = c.turn(id, .follow) { Feedback(e: e) }
              if let e = c.turn(id, .retry) {
                Feedback(e: e)
              } else if retry {
                AnswerBox(lesson: id, packet: p, kind: .retry, question: p.prompt, hint: l.hint)
              } else {
                Button(tr("Say it again in your own words", "用自己的话重说")) { retry = true }.frame(
                  minHeight: 44)
              }
              Button(tr("Finish lesson", "完成本课")) {
                guard var copy = s.course, copy.current?.id == id else { return }
                copy.update { $0.finished = s.today }
                if s.recordCourse(copy) { dismiss() }
              }.buttonStyle(Primary()).accessibilityIdentifier("finish-lesson")
            }
          }
          Text(tr("Fictional practice · AI-generated", "虚构练习 · 由 AI 生成")).font(.caption)
            .foregroundStyle(.secondary)
        }.padding(20).id(l.step)
      } else {
        Button(tr("Back to course", "返回课程")) { dismiss() }.buttonStyle(Primary()).padding()
      }
    }.id(s.course?.current?.step).scrollDismissesKeyboard(.interactively).canvas().toolbar(
      .hidden, for: .tabBar
    ).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if let c = s.course {
          Button(
            tr(
              "\(c.budget(s.today,s.due.count).minutes) min",
              "\(c.budget(s.today,s.due.count).minutes) 分钟")
          ) { timing = true }.disabled(s.coachJob != nil)
        }
      }
      .sheet(isPresented: $timing) { if let c = s.course { CoursePreferences(c: c) } }
      .onAppear {
        guard let l = s.course?.current, l.id == id, let p = l.packet else { return }
        s.adjust { c in for t in p.terms { c.exposed(t.english, s.today, Date()) } }
      }
      .onDisappear { audio.stop() }
  }
  func advance(_ l: SessionPlan) -> some View {
    Button(tr("Continue", "继续")) {
      audio.stop()
      s.adjust { c in c.update { if $0.id == id && $0.step == l.step { $0.step += 1 } } }
    }.buttonStyle(Primary()).accessibilityIdentifier("next-step")
  }
}
struct Feedback: View {
  @EnvironmentObject var s: Store
  let e: Evidence
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(e.mode.label + " · " + e.outcome).font(.caption.bold()).foregroundStyle(Color.sea)
      Text(e.answer).font(.book(.title3)).textSelection(.enabled)
      if let a = e.advice {
        Divider()
        Text(
          a.result == .style || a.result == .clear
            ? tr("Another way to say it", "另一种说法")
            : a.result == .grammar ? tr("Grammar", "语法") : tr("Meaning", "表意")
        ).font(.subheadline.bold())
        Text(a.suggestion).lineSpacing(3)
        Text(a.reason).font(.subheadline)
        if !e.dispute {
          if s.course?.queue.contains(where: {
            s.course?.lesson($0.lesson)?.packet?.phrase.key == e.phrase.key
          }) == true {
            Label(tr("In recall queue", "已安排复测"), systemImage: "checkmark").font(.subheadline)
          } else if e.kind != .transfer {
            Button {
              s.adjust { $0.enqueue(e, s.today, Date()) }
            } label: {
              Label(tr("Recall tomorrow · ", "明天复测 · ") + e.phrase, systemImage: "plus.circle")
                .multilineTextAlignment(.leading)
            }.frame(minHeight: 44).accessibilityIdentifier("queue-expression")
          }
          Button(tr("Exclude incorrect feedback", "排除误判")) {
            s.adjust { $0.exclude(e, s.today, Date()) }
          }.font(.footnote).frame(minHeight: 44)
        }
      }
    }.panel(.lilac)
  }
}

struct AnswerBox: View {
  @EnvironmentObject var s: Store
  @EnvironmentObject var audio: Speaker
  @Environment(\.scenePhase) var phase
  let lesson: UUID, packet: Packet, kind: CourseTurn, question: String, hint: Int
  @StateObject var note = VoiceNote()
  @State var text = ""
  @FocusState var focus: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(question).font(.book()).lineSpacing(4)
      if hint > 0 { Text(packet.hints[hint - 1]).panel(.butter) }
      if hint < 3 {
        Button(
          [tr("Keyword", "关键词"), tr("Sentence starter", "半句提示"), tr("Show example", "示范回答")][hint]
        ) {
          s.adjust { c in
            if kind == .transfer {
              if let i = c.queue.firstIndex(where: { $0.lesson == lesson }) {
                c.queue[i].hint = min(3, hint + 1)
              }
            } else {
              c.update { $0.hint = min(3, hint + 1) }
            }
          }
        }.frame(minHeight: 44).accessibilityIdentifier("hint")
      }
      Button {
        focus = false
        audio.stop()
        if note.recording {
          note.finish()
        } else {
          text = ""
          note.start()
        }
      } label: {
        Label(
          note.recording
            ? tr("Stop recording", "停止录音")
            : note.working
              ? tr("Checking audio…", "正在处理录音…")
              : note.clip == nil
                ? tr("Record · 45 sec", "录音 · 最长 45 秒") : tr("Record again", "重新录音"),
          systemImage: note.recording ? "stop.circle.fill" : "mic.fill")
      }.buttonStyle(Primary(light: true)).disabled(note.working).accessibilityIdentifier("record")
      if note.clip != nil {
        HStack {
          Button(tr("Play back", "试听")) { note.play() }
          Spacer()
          Button(tr("Delete recording", "删除录音")) {
            text = ""
            note.reset()
          }
        }.frame(minHeight: 44)
      }
      if !note.message.isEmpty { Text(note.message).font(.subheadline).panel(.butter) }
      TextField(tr("Type or check transcript", "打字或核对转写"), text: $text, axis: .vertical).lineLimit(
        3...8
      ).focused($focus).panel().disabled(note.working || note.recording).accessibilityIdentifier(
        "answer")
      let mode = VoiceNote.mode(text, note.transcript)
      Text(
        mode.label
          + tr(
            " · DeepSeek receives your text and task only. No pronunciation score.",
            " · DeepSeek 仅收到文字和本题上下文，不评发音。")
      ).font(.footnote).foregroundStyle(.secondary)
      Button(tr("Submit answer", "确认提交")) {
        focus = false
        let e = Evidence(
          lesson: lesson, date: s.today, at: Date(), kind: kind, mode: mode, hint: hint,
          question: question, answer: text.clean, phrase: packet.phrase)
        s.evaluate(e)
      }.buttonStyle(Primary()).disabled(
        text.clean.isEmpty || text.count > 1500 || note.working || note.recording
          || s.coachJob != nil
      ).accessibilityIdentifier("submit-answer")
    }.onChange(of: note.transcript) { _, value in if !value.isEmpty { text = value } }
      .onDisappear { note.reset() }
      .onChange(of: phase) { _, v in
        if v == .background || (v == .inactive && note.recording) {
          note.reset(keepTranscript: true)
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification))
    { _ in if note.recording { note.reset() } }
      .toolbar {
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button(tr("Done", "完成")) { focus = false }
        }
      }
  }
}

struct RevisitPage: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let id: UUID
  @State var initial: Int?
  @State var sourceID: UUID?
  @State var lessonID: UUID?
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text(tr("In a new situation", "换个场景")).font(.book(.largeTitle))
        CoachStatus()
        if let c = s.course {
          if c.pending != nil {
            PendingAnswer()
          } else if let r = c.due(s.today).first(where: { $0.id == id }),
            let packet = c.lesson(r.lesson)?.packet
          {
            Text(
              r.spoken
                ? tr(
                  "Try speaking without help. A typed response won’t replace a voice check.",
                  "请独立开口，打字不会替代口语复测。") : tr("Try without a hint first.", "先试试不看提示。")
            ).foregroundStyle(.secondary)
            let last = c.turn(r.lesson, .transfer)?.advice?.followUp
            let question =
              last.flatMap { $0.key.contains(packet.phrase.key) ? nil : $0 } ?? packet.transfer
            AnswerBox(
              lesson: r.lesson, packet: packet, kind: .transfer, question: question, hint: r.hint)
          } else if let lessonID, let e = c.turn(lessonID, .transfer),
            c.evidence.count > (initial ?? 0)
          {
            Feedback(e: e)
            if let source = c.evidence.first(where: {
              $0.id == sourceID
            }) {
              Text(tr("Previously · ", "上次作答 · ") + source.answer).panel()
            }
            Button(tr("Back to course", "返回课程")) { dismiss() }.buttonStyle(Primary())
              .accessibilityIdentifier("recall-done")
          } else {
            Button(tr("Back to course", "返回课程")) { dismiss() }
          }
        }
      }.padding(20)
    }.canvas().toolbar(.hidden, for: .tabBar).onAppear {
      if initial == nil {
        initial = s.course?.evidence.count
        sourceID = s.course?.queue.first(where: { $0.id == id })?.source
        lessonID = s.course?.queue.first(where: { $0.id == id })?.lesson
      }
    }
  }
}
struct LessonArchive: View {
  let p: Packet
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text(p.title).font(.book(.title))
        Text(tr("Fictional practice", "虚构练习")).font(.caption)
        ForEach(p.terms, id: \.english) { t in Text(t.english + " · " + t.chinese) }
        ForEach([p.listen, p.read], id: \.text) { q in
          Text(q.text).lineSpacing(5).panel()
          Text(q.question).font(.headline)
          Text(q.choices[q.answer] + " · " + q.quote)
        }
        Text(p.prompt).panel(.mist)
      }.padding(20)
    }.canvas().toolbar(.hidden, for: .tabBar)
  }
}
struct CourseReport: View {
  @EnvironmentObject var s: Store
  var body: some View {
    ScrollView {
      if let c = s.course {
        let week = c.recent(s.today)
        let recalls = week.filter { $0.kind == .transfer && $0.meetsMode }
        VStack(alignment: .leading, spacing: 16) {
          Text(tr("The last 7 days", "近七天表现")).font(.book(.largeTitle))
          Text(tr("Independent answers", "独立完成")).font(.book(.title2))
          VStack(spacing: 12) {
            metric(tr("Listening", "听力"), week.filter { $0.mode == .listening })
            metric(tr("Reading", "阅读"), week.filter { $0.mode == .reading })
            metric(tr("Spoken", "开口"), week.filter { $0.mode == .voice })
            metric(tr("Typed", "打字"), week.filter { $0.mode == .typed })
            if week.contains(where: { $0.mode == .corrected }) {
              HStack {
                Text(tr("Edited transcript", "修订转写"))
                Spacer()
                Text(tr("Assisted only", "仅辅助练习"))
              }
            }
            metric(tr("New situations", "换场景复测"), recalls)
            Divider()
            Text(
              tr(
                "Of \(week.count) rated answers, \(week.filter{$0.correct==true && !$0.independent}.count) with help and \(week.filter{$0.correct==false}.count) to retry. \(c.queue.count) recalls pending.",
                "共评估 \(week.count) 次，借助帮助完成 \(week.filter{$0.correct==true && !$0.independent}.count) 次，未达标 \(week.filter{$0.correct==false}.count) 次。待复测 \(c.queue.count) 条。"
              ))
          }.panel()
          VStack(alignment: .leading, spacing: 10) {
            Toggle(
              tr("Adapt next lessons", "自动调整后续课程"),
              isOn: Binding(get: { c.adapt }, set: { v in s.adjust { $0.adapt = v } })
            ).disabled(s.coachJob != nil)
            if let weak = c.weakness(s.today) {
              Text(weak.mode.label + " · " + weak.phrase).font(.headline)
              Text(
                tr(
                  "Missed twice in seven days. Your next lesson will focus on this one expression.",
                  "近七天同一能力两次未达标。下次备课集中练这一个表达。"))
            } else {
              Text(
                c.adapt
                  ? tr(
                    "Keep the planned pace. No repeated difficulty detected in this course.",
                    "本课程暂无重复困难，按计划练习。")
                  : tr("Use the planned pace. Prior lessons stay unchanged.", "恢复计划强度，保留旧课。"))
            }
          }.panel(.mist)
          Text(tr("All attempts", "全部记录")).font(.book())
          ForEach(c.evidence.reversed()) { e in
            DisclosureGroup {
              Text(e.question).padding(.vertical, 8)
              if e.advice != nil { Feedback(e: e) } else { Text(e.answer + " · " + e.outcome) }
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                Text(e.date + " · " + e.mode.label + " · " + e.outcome).font(.subheadline.bold())
                Text(
                  (e.kind == .transfer ? tr("Recall · ", "复测 · ") : "") + e.phrase
                    + tr(" · Hint \(e.hint)", " · 提示 \(e.hint) 级")
                ).font(.footnote)
              }.frame(minHeight: 44)
            }.panel()
          }
        }.padding(20)
      }
    }.canvas().toolbar(.hidden, for: .tabBar)
  }
  func metric(_ title: String, _ list: [Evidence]) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text(
        list.isEmpty
          ? tr("Not tested", "未测") : "\(list.filter(\.independent).count) / \(list.count)"
      ).bold().monospacedDigit()
    }
  }
}
