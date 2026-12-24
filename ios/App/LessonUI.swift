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
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    ScrollView {
      if let c = s.course, let l = c.current, l.id == id, l.day == s.today, let p = l.packet {
        VStack(alignment: .leading, spacing: 16) {
          HStack(spacing: 5) {
            ForEach(0..<6, id: \.self) { i in
              Capsule().fill(
                i < l.step ? Color.sea : i == l.step ? Color.leaf : Color.secondary.opacity(0.18)
              ).frame(height: 6)
            }
          }
          let heading =
            type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
          heading {
            Text(
              [
                tr("Expressions", "本课表达"), tr("Listen", "听对白"), tr("Read", "读短文"),
                tr("Your turn", "轮到你了"), tr("Follow-up", "追问"), tr("Reflection", "回看"),
              ][l.step]
            ).font(.book(.largeTitle))
              .frame(maxWidth: .infinity, alignment: .leading)
            Button {
              timing = true
            } label: {
              let minutes = c.budget(s.today, s.due.count).minutes
              Label(tr("\(minutes) min", "\(minutes) 分钟"), systemImage: "clock")
                .font(.subheadline.weight(.medium)).fixedSize()
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(Color.sheet, in: Capsule())
            }.buttonStyle(.plain).accessibilityIdentifier("lesson-time").disabled(s.coachJob != nil)
          }
          CoachStatus()
          if c.pending != nil {
            PendingAnswer()
          } else {
            switch l.step {
            case 0:
              LessonPoster(
                photo: PhotoPlate(lesson: l, plan: c.plan), title: p.title,
                caption: tr("Lesson ", "第 ") + String(l.position)
                  + tr("   ·   Week ", " 课   ·   第 ") + String(l.week) + tr("", " 周"))
              Text(c.plan.success).lineSpacing(4).foregroundStyle(.secondary)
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
                  HStack(spacing: 12) {
                    Image(systemName: audio.playing ? "stop.fill" : "play.fill")
                      .font(.title3).foregroundStyle(.white).frame(width: 52, height: 52)
                      .background(Color.navy, in: Circle())
                    Text(audio.playing ? tr("Stop", "停止") : tr("Play dialogue", "听对白"))
                      .font(.headline).foregroundStyle(Color.ink)
                  }.frame(maxWidth: .infinity, minHeight: 109, alignment: .leading).padding(
                    .horizontal, 17
                  )
                  .background {
                    PhotoPlate(lesson: l, plan: c.plan, softened: true)
                  }
                  .clipShape(RoundedRectangle(cornerRadius: 19))
                }.buttonStyle(.plain).accessibilityIdentifier("listen-dialogue")
                if !l.transcript && result == nil {
                  Button(tr("Reveal transcript · counts as help", "查看文本，记为使用提示")) {
                    s.adjust { $0.update { $0.transcript = true } }
                  }.frame(minHeight: 44)
                }
              }
              if !listening || l.transcript || result != nil {
                if !listening {
                  PhotoPlate(lesson: l, plan: c.plan).frame(
                    height: 144
                  )
                  .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                Text(quiz.text).font(.editorial(21, relativeTo: .body)).lineSpacing(5)
                  .textSelection(.enabled).foregroundStyle(Color.ink)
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
                    Text(["A", "B", "C"][i]).font(.subheadline.weight(.semibold))
                      .frame(width: 33, height: 33).background(Color.paper, in: Circle())
                      .accessibilityHidden(true)
                    Text(v)
                    Spacer()
                    if let result {
                      Image(
                        systemName: i == quiz.answer
                          ? "checkmark.circle.fill" : result.answer == v ? "xmark.circle" : "circle"
                      )
                    }
                  }.multilineTextAlignment(.leading).foregroundStyle(Color.ink)
                    .padding(.horizontal, 15).padding(.vertical, 13)
                    .background(
                      result != nil && i == quiz.answer ? Color.mist : Color.sheet,
                      in: RoundedRectangle(cornerRadius: 17))
                }.disabled(result != nil || (listening && !l.heard && !l.transcript))
                  .accessibilityIdentifier("choice-\(i)")
              }
              if let result {
                Text(result.outcome + " · " + quiz.quote).panel(.butter)
                advance(l)
              }
            case 3:
              SpeakingScene(
                photo: PhotoPlate(lesson: l, plan: c.plan),
                tag: tr("Speaking", "口语"))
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
              LessonTakeaways(course: c, lesson: l, packet: p)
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
    VStack(alignment: .leading, spacing: 13) {
      if let a = e.advice {
        SpeakingComparison(mode: e.mode.label + " · " + e.outcome, answer: e.answer, advice: a)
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
      } else {
        Text(e.mode.label + " · " + e.outcome).font(.subheadline.weight(.semibold)).foregroundStyle(
          Color.sea)
        Text(e.answer).font(.editorial(21, relativeTo: .body)).textSelection(.enabled)
      }
    }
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
      Text(question).font(.editorial(28, relativeTo: .title2)).lineSpacing(3)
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
        RecordPrompt(note: note)
      }.buttonStyle(.plain).disabled(note.working).accessibilityIdentifier("record")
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
        if focus {
          ToolbarItem(placement: .confirmationAction) {
            Button(tr("Done", "完成")) { focus = false }
              .accessibilityIdentifier("finish-typing")
          }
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
            SpeakingScene(
              photo: PhotoPlate(lesson: c.lesson(r.lesson), plan: c.plan),
              tag: tr("New situation", "换场景复测"))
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
  let p: Packet, photo: PhotoPlate
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        LessonPoster(photo: photo, title: p.title, caption: tr("Fictional practice", "虚构练习"))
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
      if !list.isEmpty {
        ProgressView(value: Double(list.filter(\.independent).count), total: Double(list.count))
          .frame(maxWidth: 75).tint(.sea).accessibilityHidden(true)
      }
      Text(
        list.isEmpty
          ? tr("Not tested", "未测") : "\(list.filter(\.independent).count) / \(list.count)"
      ).bold().monospacedDigit()
    }
  }
}

struct SpeakingScene: View {
  let photo: PhotoPlate, tag: String
  var body: some View {
    photo
      .frame(height: 174)
      .overlay(alignment: .bottomLeading) {
        Label(tag, systemImage: "mic")
          .font(.subheadline.weight(.medium))
          .foregroundStyle(Color.ink)
          .padding(.vertical, 7).padding(.horizontal, 13)
          .background(Color.sheet.opacity(0.94), in: Capsule()).padding(14)
      }.clipShape(RoundedRectangle(cornerRadius: 21))
  }
}

struct RecordPrompt: View {
  @ObservedObject var note: VoiceNote
  var body: some View {
    VStack(spacing: 14) {
      Image(systemName: note.recording ? "stop.fill" : "mic")
        .font(.system(size: 30, weight: .medium))
        .foregroundStyle(Color.white)
        .frame(width: 67, height: 67)
        .background(note.recording ? Color.red : Color.navy, in: Circle())
        .padding(8).background(Color.mist, in: Circle()).accessibilityHidden(true)
      Text(
        note.recording
          ? tr("Stop recording", "停止录音")
          : note.working
            ? tr("Checking audio…", "正在处理录音…")
            : note.clip == nil
              ? tr("Record · 45 sec", "录音 · 最长 45 秒") : tr("Record again", "重新录音")
      )
      .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
    }.frame(maxWidth: .infinity).contentShape(Rectangle())
  }
}

struct SpeakingComparison: View {
  let mode: String, answer: String, advice: Advice
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 9) {
        Text(mode).font(.subheadline.weight(.medium)).foregroundStyle(Color.sea)
        Text(answer).font(.editorial(22, relativeTo: .title3)).textSelection(.enabled)
      }.panel()
      VStack(alignment: .leading, spacing: 9) {
        Text(
          advice.result == .style || advice.result == .clear
            ? tr("Another way to say it", "另一种说法")
            : advice.result == .grammar ? tr("Grammar", "语法") : tr("Meaning", "表意")
        )
        .font(.subheadline.weight(.medium)).foregroundStyle(Color.sea)
        Text(advice.suggestion).font(.editorial(23, relativeTo: .title3)).lineSpacing(3)
          .textSelection(.enabled)
      }.panel(.mist)
      Text(tr("Why it works", "为什么这样说")).font(.book())
      Text(advice.reason).font(.body).lineSpacing(3)
    }
  }
}

struct LessonTakeaways: View {
  let course: Course, lesson: SessionPlan, packet: Packet
  var body: some View {
    let events = course.evidence.filter { $0.lesson == lesson.id && $0.eligible }
    let recalls = course.queue.filter { $0.lesson == lesson.id && !$0.paused }
    VStack(alignment: .leading, spacing: 12) {
      Text(tr("What you practised", "本课学习回顾")).font(.book())
      Text(packet.terms.map(\.english).joined(separator: "  ·  "))
        .font(.editorial(24, relativeTo: .title2)).foregroundStyle(Color.sea)
      Text(
        tr(
          "\(events.filter(\.independent).count) independent answers out of \(events.count) rated",
          "共评估 \(events.count) 次，独立完成 \(events.filter(\.independent).count) 次")
      ).font(.subheadline)
      if let next = recalls.sorted(by: { $0.day < $1.day }).first {
        Label(tr("Next recall · ", "下次复测 · ") + next.day, systemImage: "calendar")
          .font(.subheadline.weight(.medium))
      }
    }.panel(.mist)
  }
}

struct LessonPoster: View {
  let photo: PhotoPlate, title: String, caption: String
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Spacer(minLength: 60)
      Text(caption).font(.subheadline.weight(.medium))
      Text(title).font(.editorial(30, relativeTo: .title))
    }.padding(18).frame(maxWidth: .infinity, minHeight: 183, alignment: .bottomLeading)
      .foregroundStyle(Color.white)
      .background {
        photo
          .overlay(
            LinearGradient(
              colors: [.clear, Color.black.opacity(0.25), Color.black.opacity(0.88)],
              startPoint: .top, endPoint: .bottom))
      }.clipShape(RoundedRectangle(cornerRadius: 21))
  }
}
