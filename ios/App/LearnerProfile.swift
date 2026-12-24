import Foundation

extension Dictionary where Key == String, Value == String {
  var profileCacheKey: String {
    guard !isEmpty else { return "" }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(self).base64EncodedString()) ?? ""
  }
}

enum ProfileField: String, CaseIterable {
  case background, language, situations, exam, preferences, instructions
  var title: String {
    switch self {
    case .background: return tr("Background", "个人背景")
    case .language: return tr("First language", "母语")
    case .situations: return tr("Where I use English", "使用场景")
    case .exam: return tr("Exam results", "考试成绩")
    case .preferences: return tr("How I like to learn", "学习偏好")
    case .instructions: return tr("What Ink should remember", "其他长期要求")
    }
  }
  var placeholder: String {
    switch self {
    case .background: return tr("Your work, studies or field", "工作、专业或行业")
    case .language: return tr("Language you know best", "你最熟悉的语言")
    case .situations: return tr("Interviews, travel, presentations", "用户访谈、旅行、产品演示")
    case .exam: return tr("Test, score and date", "考试名称、成绩和日期")
    case .preferences: return tr("Examples first, then explanations", "先给例句，再解释")
    case .instructions: return tr("What to include or avoid", "希望多练什么，避开什么")
    }
  }
}

struct LearnerProfile: Codable, Equatable {
  var fields = [String: String]()
  var unsure = false
  var minutes: Int?
  var weekdays = Set<Int>()
  var online = false
  var hidden = Set<String>()
  var corrections = [String: String]()
  subscript(_ key: ProfileField) -> String {
    get { fields[key.rawValue] ?? "" }
    set { fields[key.rawValue] = newValue.isEmpty ? nil : newValue }
  }
  var valid: Bool {
    fields.allSatisfy { ProfileField(rawValue: $0.key) != nil && $0.value.count <= 500 }
      && minutes.map { (5...60).contains($0) } != false
      && weekdays.isSubset(of: Set(1...7)) && hidden.count <= 100
      && hidden.allSatisfy { $0.count <= 120 }
      && corrections.count <= 50
      && corrections.allSatisfy { $0.key.count <= 120 && $0.value.count <= 500 }
  }
  func time(on day: String) -> Int? {
    guard let date = Day.date(day),
      weekdays.isEmpty || weekdays.contains(Day.calendar.component(.weekday, from: date))
    else { return nil }
    return minutes
  }
}

extension Plan {
  var profile: LearnerProfile {
    get { personal ?? LearnerProfile() }
    set { personal = newValue == LearnerProfile() ? nil : newValue }
  }
  var sharedPlan: Plan {
    var result = self
    result.personal = nil
    return result
  }
  var displayedLevel: String { profile.unsure ? tr("Not sure", "暂不确定") : level }
  var introduction: String {
    let parts = [profile[.background], goal, profile[.situations], interest, profile[.preferences]]
      .map(\.clean).filter { !$0.isEmpty }
    return parts.joined(separator: " · ")
  }
  // Only map known categories. Free-form personal notes must never become search terms.
  var localTopics: [String] {
    let context = [profile[.situations], profile[.background]].joined(separator: " ").key
    guard !context.isEmpty else { return [] }
    let rules = [
      ("interviews", ["访谈", "面试", "interview"]), ("business", ["会议", "meeting", "sales", "商务"]),
      ("developer gtm", ["产品演示", "product demo", "增长", "growth", "marketing"]),
      ("ai", ["人工智能", "机器学习", " ai ", "llm"]), ("product design", ["产品设计", "product design"]),
      ("travel", ["travel", "旅游", "旅行"]), ("software", ["software", "开发", "编程"]),
    ]
    return rules.compactMap { topic, words in
      words.contains(where: (" " + context + " ").contains) ? topic : nil
    }
  }
}

enum EnglishSkill: String, CaseIterable, Identifiable {
  case vocabulary, reading, listening, speaking, writing, grammar, transfer
  var id: String { rawValue }
  var title: String {
    switch self {
    case .vocabulary: return tr("Word recall", "词汇复习")
    case .reading: return tr("Reading", "阅读理解")
    case .listening: return tr("Listening tasks", "听力练习")
    case .speaking: return tr("Speaking", "独立口述")
    case .writing: return tr("Written answers", "书面表达")
    case .grammar: return tr("Grammar", "语法")
    case .transfer: return tr("New situations", "新场景应用")
    }
  }
  var drill: String {
    switch self {
    case .vocabulary: return tr("Recall without a hint", "不看提示回忆单词")
    case .reading: return tr("Read for the main idea", "读完短文概括主旨")
    case .listening: return tr("Listen before reading", "先听一遍，再看原文")
    case .speaking: return tr("Answer aloud without hints", "不看提示独立口述")
    case .writing: return tr("Write a short reply", "独立写一段回复")
    case .grammar: return tr("Rewrite a sentence", "练习改写句子")
    case .transfer: return tr("Use a phrase in a new setting", "换个场景使用学过的表达")
    }
  }
}

struct ProfileScore {
  var passed = 0, total = 0
  var examples = [String]()
  mutating func record(_ pass: Bool, _ title: String) {
    total += 1
    if pass { passed += 1 }
    if !pass && examples.count < 3 { examples.append(title) }
  }
  var fraction: String { "\(passed)/\(total)" }
  var needsWork: Bool { total >= 3 && passed * 3 < total * 2 }
}

struct ProfileReport {
  var scores = [EnglishSkill: ProfileScore]()
  var methods = [Mode: ProfileScore]()
  var weak = [TaskCard]()
  var seen = Set<String>(), recognized = Set<String>(), spoken = Set<String>()
  var activity = Set<String>()
  var hints = 0, edited = 0, liveTasks = 0, achieved = 0
  var topics = [String: Int]()
  var sessions = [Int](), hours = [Int: Int]()
  var from: String, until: String
  subscript(_ skill: EnglishSkill) -> ProfileScore { scores[skill] ?? ProfileScore() }

  init(_ data: Archive, index: [String: Material], today: String) {
    from = Day.add(today, -27)
    until = today
    let window = min(from, today)...today
    var last = [String: Attempt]()
    var latestSkill = [String: Attempt]()
    var latestOrder = [String]()
    var compared = Set<String>()
    // Pair each word's first scored test of a day with its last exercise on a previous day.
    // Use only the latest pair for that word. Same-day retries cannot improve the ratio.
    let ordered = data.attempts.sorted { $0.day < $1.day }
    for a in ordered.reversed() where a.day <= today && index[a.item]?.isTerm == true {
      seen.insert(a.item)
      let key = Memory.key(a.item, a.mode)
      if latestSkill[key] == nil {
        latestSkill[key] = a
        latestOrder.append(key)
      }
      if window.contains(a.day) {
        activity.insert(a.day)
        if a.usedHint == true { hints += 1 }
      }
      if let test = last[a.item], test.day > a.day {
        if window.contains(test.day), let result = test.correct, test.usedHint != true,
          compared.insert(a.item).inserted
        {
          methods[a.mode, default: ProfileScore()].record(result, test.title)
        }
        last[a.item] = nil
      }
      if a.correct != nil { last[a.item] = a }
    }
    for key in latestOrder {
      guard let a = latestSkill[key] else { continue }
      if a.mode == .meaning && a.rating > 1 && a.correct != false && a.usedHint != true {
        recognized.insert(a.item)
      }
      guard window.contains(a.day), let m = index[a.item] else { continue }
      let pass = (a.correct ?? (a.rating > 1)) && a.usedHint != true
      if a.mode == .dictation && a.correct != nil {
        scores[.listening, default: ProfileScore()].record(pass, m.title)
      } else if a.mode != .dialogue {
        scores[.vocabulary, default: ProfileScore()].record(pass, m.title)
      }
      if !pass && weak.count < 10 {
        weak.append(TaskCard(item: m, mode: a.mode.supports(m) ? a.mode : .recall))
      }
    }
    for id in data.answers.keys.sorted() {
      guard let m = index[id], m.kind != .word, let quiz = m.quiz, let answers = data.answers[id]
      else { continue }
      let dates = data.answerDates?[id] ?? []
      for (i, choice) in answers.enumerated()
      where quiz.indices.contains(i) && dates.indices.contains(i)
        && window.contains(dates[i]) && quiz[i].choices.indices.contains(choice)
      {
        activity.insert(dates[i])
        scores[m.kind == .reading ? .reading : .listening, default: ProfileScore()].record(
          choice == quiz[i].answer, m.title)
      }
    }
    for e in (data.course?.evidence ?? []).reversed() where e.eligible && e.date <= today {
      if e.mode == .voice && e.independent && !e.phrase.clean.isEmpty
        && PhotoBrief.has(e.answer.key, e.phrase.key)
      {
        spoken.insert(e.phrase.key)
      }
      guard window.contains(e.date) else { continue }
      activity.insert(e.date)
      if e.hint > 0 { hints += 1 }
      if e.mode == .corrected {
        edited += 1
        continue
      }
      let skill: EnglishSkill
      switch e.mode {
      case .reading: skill = .reading
      case .listening: skill = .listening
      case .voice: skill = .speaking
      case .typed: skill = .writing
      case .corrected: continue
      }
      scores[skill, default: ProfileScore()].record(e.independent, e.question)
      if e.kind == .transfer && e.meetsMode {
        scores[.transfer, default: ProfileScore()].record(e.independent, e.question)
      }
      if let result = e.advice?.result, result != .meaning, e.hint == 0 {
        scores[.grammar, default: ProfileScore()].record(result != .grammar, e.question)
      }
    }
    for situation in data.learner?.drills ?? [] {
      for response in situation.history ?? [] where window.contains(response.date) {
        activity.insert(response.date)
        if response.mode == .corrected {
          edited += 1
          continue
        }
        guard response.mode == .voice || response.mode == .typed else { continue }
        scores[response.mode == .voice ? .speaking : .writing, default: ProfileScore()]
          .record(response.feedback.pass, response.cue)
        if response.feedback.result != .meaning {
          scores[.grammar, default: ProfileScore()].record(
            response.feedback.result != .grammar, response.cue)
        }
      }
    }
    for chat in [data.live].compactMap({ $0 }) + (data.pastChats ?? []) {
      if chat.turns.contains(where: \.independentVoice) { spoken.insert(chat.target.key) }
      if chat.finished {
        liveTasks += 1
        if chat.achieved { achieved += 1 }
      }
    }
    for key in (data.exerciseDays ?? [:]).keys where window.contains(key) { activity.insert(key) }
    for id in data.saved {
      if let topic = index[id]?.topic?.clean, !topic.isEmpty, topic.count <= 80,
        !data.plan.interest.key.contains(topic.key),
        !data.plan.profile.hidden.contains("topic." + topic.key)
      {
        topics[topic, default: 0] += 1
      }
    }
    var previous: Date?
    for time in data.studyEvents ?? [] where window.contains(Day.key(time)) {
      activity.insert(Day.key(time))
      let elapsed = time.timeIntervalSince(previous ?? time)
      if previous == nil || elapsed > 300 || elapsed < 0
        || Day.key(previous ?? time) != Day.key(time)
      {
        sessions.append(0)
        hours[Day.calendar.component(.hour, from: time), default: 0] += 1
      } else {
        sessions[sessions.count - 1] += Int(elapsed)
      }
      previous = time
    }
  }

  func focus(_ profile: LearnerProfile) -> [EnglishSkill] {
    EnglishSkill.allCases.filter {
      self[$0].needsWork && !profile.hidden.contains($0.id) && profile.corrections[$0.id] == nil
    }
  }
}

extension Store {
  var profileReport: ProfileReport { ProfileReport(data, index: index, today: today) }
  var teachingContext: [String: String] {
    let p = data.plan
    let extra = p.profile
    guard extra.online else { return [:] }
    var context = extra.fields
    context["level"] = p.displayedLevel
    context["goal"] = p.goal
    context["interests"] = p.interest
    context["practice"] = profileReport.focus(extra).map(\.rawValue).joined(separator: ", ")
    for (key, value) in extra.corrections { context["feedback." + key] = value }
    return context
  }
}
