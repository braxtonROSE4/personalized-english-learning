import SwiftUI

extension Store {
  // The assignment and the next suggestion are separate. Finishing a quiz must
  // not silently add another required article to the same day.
  func finishedToday(_ kind: Kind) -> Material? {
    let ids = data.completed.union(data.answers.keys)
    return ids.sorted().lazy.compactMap { self.index[$0] }.first {
      $0.kind == kind && self.readingFinishedToday($0)
    }
  }

  func dayMaterial(_ kind: Kind) -> Material? {
    guard kind != .word else { return nil }
    if kind == .reading, let assigned = pendingMacReading { return assigned }
    if let last = resumeMaterial(kind) { return last }
    // Older archives have answers and read marks but no position bookmark.
    if !data.answers.isEmpty || !data.completed.isEmpty,
      let started = catalog.first(where: {
        $0.kind == kind && (data.completed.contains($0.id) || !(data.answers[$0.id] ?? []).isEmpty)
          && !finishedReading($0)
      }) { return started }
    if interests.isEmpty, data.materials.isEmpty, let first = catalog.first(where: {
      $0.kind == kind && $0.id.hasPrefix("field-") && !finishedReading($0)
    }) { return first }
    if let item = pick(kind), !finishedReading(item) { return item }
    return catalog.first { $0.kind == kind && !finishedReading($0) }
  }

  @discardableResult func setStudyMinutes(_ minutes: Int?, for day: String) -> Bool {
    guard today == day, testingCalendar || today == Day.key(),
      minutes.map({ (5...60).contains($0) }) ?? true, coachJob == nil, data.pending == nil
    else { return false }
    guard minutes != availableMinutes else { return true }
    var state = learner
    state.today = minutes == nil ? nil : day
    state.minutes = minutes
    return edit { archive in
      archive.learner = state
      guard var course = archive.course else { return }
      if course.specialDay != day { course.topic = "" }
      course.specialDay = day
      course.minutes = minutes
      archive.course = course
    }
  }

  var studyDay: StudyDay {
    let due = reviewWords.count
    let limit = dailyLimit
    let done = wordsDone
    let read = finishedToday(.reading)
    let assigned = pendingMacReading
    let article = assigned ?? resumeMaterial(.reading) ?? read ?? dayMaterial(.reading)
    let courseDue = course.map { c in
      c.current?.day == today || c.pending != nil || !c.due(today).isEmpty
    } ?? false
    let readDue = assigned != nil || (read == nil && article != nil && availableMinutes == nil)
    return StudyDay(day: today, minutes: availableMinutes, done: done, limit: limit, due: due,
      wordsFinished: done >= limit || (due == 0 && newSlots == 0),
      article: article, readToday: read != nil, readDue: readDue, courseDue: courseDue)
  }
}

struct StudyDay {
  let day: String
  let minutes: Int?
  let done, limit, due: Int
  let wordsFinished: Bool
  let article: Material?
  let readToday, readDue, courseDue: Bool
  var finished: Bool { wordsFinished && !readDue && !courseDue }
}

struct StudyDayView: View {
  @EnvironmentObject private var s: Store
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var size
  @State private var reader: Material?
  var body: some View {
    let plan = s.studyDay
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if plan.finished {
          Label(tr("Today’s plan is complete", "今天的计划已完成"), systemImage: "checkmark.circle.fill")
            .font(.headline).panel(InkUI.green).accessibilityIdentifier("day-complete")
        }
        pacing(plan)
        VStack(alignment: .leading, spacing: 0) {
          wordTasks(plan)
          if plan.courseDue { courseTask }
          if plan.readDue, let item = plan.article { materialTask(item) }
        }.padding(.horizontal, 14).background(Color.sheet, in: RoundedRectangle(cornerRadius: 22))
        let audio = s.resumeMaterial(.listening) ?? s.finishedToday(.listening) ?? s.dayMaterial(.listening)
        if audio != nil || (plan.article != nil && !plan.readDue) {
          if plan.readToday && plan.article.map({ !s.finishedReading($0) }) == true {
            Label(tr("Today’s reading is complete", "今日阅读已完成"), systemImage: "checkmark.circle.fill")
              .font(.subheadline).foregroundStyle(Color.sea)
          }
          Text(tr("More practice", "更多练习")).font(.headline).accessibilityAddTraits(.isHeader)
          VStack(spacing: 0) {
            if !plan.readDue, let item = plan.article { materialTask(item) }
            if let audio { materialTask(audio) }
          }.padding(.horizontal, 14).background(Color.sheet, in: RoundedRectangle(cornerRadius: 22))
        }
        Button { s.openShelf() } label: {
          Label(tr("Choose from Library", "去书库挑选"), systemImage: "books.vertical")
            .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
        }.accessibilityIdentifier("day-library")
      }.padding(.horizontal, 20).padding(.bottom, 20).foregroundStyle(Color.ink)
    }.canvas().buttonStyle(.plain)
      .navigationTitle(tr("Today", "今天")).navigationBarTitleDisplayMode(.inline)
      .toolbar(.visible, for: .navigationBar)
      .navigationDestination(item: $reader) { Reader(item: $0) }
  }

  private func pacing(_ plan: StudyDay) -> some View {
    let canEdit = s.coachJob == nil && s.data.pending == nil
    let minutes = plan.minutes
    return VStack(alignment: .leading, spacing: 12) {
      Text(minutes.map { s.learner.budget(plan.day) == nil ? tr("Usual time · \($0) min","常规时长 · \($0) 分钟") : tr("Today only · \($0) min", "仅今天 · \($0) 分钟") }
        ?? tr("Minutes for today", "今天学几分钟"))
        .font(.book(.title2)).accessibilityIdentifier("day-budget")
      let layout = size.isAccessibilitySize
        ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
      layout {
        ForEach([5, 10, 15, 30, 60], id: \.self) { n in
          Button { s.setStudyMinutes(n, for: plan.day) } label: {
            Text(String(n)).font(.body.weight(.semibold).monospacedDigit())
              .frame(maxWidth: .infinity, minHeight: 44)
              .foregroundStyle(minutes == n ? Color.sheet : Color.ink)
              .background(minutes == n ? Color.ink : Color.sheet, in: Capsule())
          }.accessibilityLabel(tr("\(n) minutes", "\(n) 分钟"))
            .accessibilityIdentifier("day-minutes-\(n)")
            .accessibilityAddTraits(minutes == n ? .isSelected : [])
        }
      }.disabled(!canEdit)
      Text(tr("Minutes estimate today’s word and course load. Reading and listening take extra time.",
        "系统按分钟估算今天的词汇和课程量，阅读和听力需另留时间。"))
        .font(.footnote).fixedSize(horizontal: false, vertical: true)
      if !canEdit {
        Text(tr("Finish the pending change or course update first.", "请先处理待确认的修改或等待课程更新完成。"))
          .font(.footnote)
      }
      if s.learner.budget(plan.day) != nil {
        Button { s.setStudyMinutes(nil, for: plan.day) } label: {
          Label(tr("Restore usual plan", "恢复常规计划"), systemImage: "arrow.uturn.backward")
            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }.foregroundStyle(Color.sea).disabled(!canEdit).accessibilityIdentifier("day-restore")
      }
    }.panel(InkUI.blue)
  }

  @ViewBuilder private func wordTasks(_ plan: StudyDay) -> some View {
    if plan.wordsFinished {
      row("checkmark.circle.fill", tr("Words complete", "词汇已完成"), s.wordProgress, complete: true)
    } else {
      if plan.due > 0 {
        Button {
          if s.schedule.cards.isEmpty { dismiss() } else { s.startRound(Array(s.reviewWords.prefix(10))) }
        } label: {
          row("arrow.counterclockwise", tr("Review due words", "复习到期词汇"),
            tr("\(plan.due) left · Daily limit \(s.data.plan.reviewCap)",
               "还剩 \(plan.due) 个 · 每日上限 \(s.data.plan.reviewCap) 个"))
        }.accessibilityIdentifier("day-review")
      }
      if s.newSlots > 0 {
        let empty = s.schedule.cards.isEmpty
        Button {
          if empty || plan.due == 0 { dismiss() } else { s.startRound(s.schedule.cards) }
        } label: {
          row("rectangle.stack", empty ? tr("Choose another word list", "更换词库") : tr("New words", "学习新词"),
            empty ? tr("Use Words on the home screen.", "回到首页，点「词库」选择其他词库。") :
              tr("\(s.learned) of \(s.learned + s.newSlots) new words · \(s.newSlots) left",
                 "已学 \(s.learned) / \(s.learned + s.newSlots) 个新词 · 还剩 \(s.newSlots) 个"))
        }.accessibilityIdentifier("day-words")
      }
    }
    let deferred = s.deferredReviews
    if deferred > 0 {
      Text(tr("\(deferred) more due words carry over.", "另有 \(deferred) 个到期词顺延。"))
        .font(.footnote).foregroundStyle(Color.sea).padding(.bottom, 12)
        .accessibilityIdentifier("day-deferred")
    }
  }

  private var courseTask: some View {
    NavigationLink {
      CourseHub(seed: "")
    } label: {
      let c = s.course
      let recalls = c?.due(s.today).count ?? 0
      let detail = recalls > 0 ? tr("\(recalls) recalls due", "有 \(recalls) 条到期复测")
        : c?.current?.packet?.title ?? c?.current?.action ?? ""
      row("calendar", c?.pending == nil ? tr("Today’s course", "今日课程") :
        tr("Resume your answer", "继续处理上次作答"), detail)
    }.accessibilityIdentifier("day-course")
  }

  private func materialTask(_ item: Material) -> some View {
    let done = s.finishedReading(item)
    let reading = item.kind == .reading
    let title = item.kind.label + " · " + item.readingDuration
    return Button { reader = item } label: {
      row(done ? "checkmark.circle.fill" : item.kind.icon, title,
        item.title + "\n" + s.readingStatus(item), complete: done)
    }.accessibilityIdentifier(reading ? "day-article" : "day-listen")
  }

  private func row(_ icon: String, _ title: String, _ detail: String, complete: Bool = false) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.title3).foregroundStyle(Color.sea)
        .frame(width: 38, height: 38).background(complete ? InkUI.green : Color.mist, in: Circle())
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }.fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      if !complete { Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary) }
    }.multilineTextAlignment(.leading).padding(.vertical, 14).contentShape(Rectangle())
  }
}
