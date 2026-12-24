import Foundation
import SwiftUI

@MainActor final class Store: ObservableObject {
  // Queue reads during a single update share the same archive, day and library index.
  var wordCache = WordQueueCache()
  @Published private(set) var data = Archive() {
    didSet { wordCache = WordQueueCache() }
  }
  @Published var error: String?
  @Published var coachBusy = ""
  @Published var coachError = ""
  @Published var proposal: Outline? {
    didSet { if proposal == nil { proposedDates = [] } }
  }
  @Published var proposedDates = [SessionPlan]()
  @Published var refilling = false
  @Published var refillError = ""
  var refillJob: Task<Void, Never>?
  var refillToken = UUID()
  @Published var feedBusy = false
  @Published var feedError = ""
  var feedJob: Task<Void, Never>?
  var feedToken = UUID()
  var tutor = Tutor()
  var entryWorker: Task<Void, Never>?
  var entryFollowUp = false
  var entryToken = UUID()
  var entryDay = ""
  @Published var entryRevision = 0
  @Published var translationStatus = ""
  @Published var wordArt = WordPhotoPlanner.Records()
  @Published var photoStatus = ""
  var photoJob: Task<Void,Never>?
  var photoToken = UUID()
  var photoFollowUp = false
  var photoExamples = [String: String]()
  lazy var photoVocabulary = Set(base.filter(\.isTerm).map { $0.title.key })
  lazy var photoPlanner: WordPhotoPlanner = {
    let url = file.deletingLastPathComponent().appendingPathComponent(file.lastPathComponent + ".photos")
    return WordPhotoPlanner(client:tutor.client,file:url)
  }()
  var coachJob: Task<Void, Never>?
  var coachToken = UUID()
  #if DEBUG
    var testingCalendar = false
  #else
    let testingCalendar = false
  #endif
  @Published var today = Day.key() {
    didSet { if today != oldValue { wordCache = WordQueueCache() } }
  }
  @Published var ready = false
  @Published var activeTab: LearningPage = .vocabulary
  @Published var showLibrary = false
  @Published var showProgress = false
  @Published var liveRequest: Material?
  var visiblePage: LearningPage {
    if activeTab == .notebook && showLibrary { return .library }
    if activeTab == .vocabulary && showProgress { return .progress }
    return activeTab
  }
  func openShelf() {
    activeTab = .notebook
    showLibrary = true
  }
  func openLive(_ item: Material) {
    // A personal annotation may serve as the local definition. Never send it as a scene prompt.
    if data.clips?.contains(where: { $0.id == item.id }) == true {
      liveRequest = Material(kind: .word, title: item.title, body: "")
    } else {
      liveRequest = item
    }
    activeTab = .live
  }
  @Published var presentingAgent = false
  @Published var suggestedQuestion: String?
  func openPageAgent(shelf: ShelfFocus = .all) {
    let question: String
    switch visiblePage {
    case .vocabulary:
      question = vocabularyQuestion(todayCards.first?.item ?? todayWords.first)
    case .practice:
      if course?.current != nil {
        question = tr("How should I prepare for my next lesson?", "下一课我该怎么准备？")
      } else {
        question = tr("Give me a two-minute speaking drill on a topic I like.", "按我的兴趣安排两分钟口语练习。")
      }
    case .notebook: question = ShelfFocus.notebook.question
    case .live: question = tr("How do I sound more natural in conversation?", "怎么让日常对话听起来更自然？")
    case .library: question = shelf.question
    case .progress:
      question = tr(
        "Based on this week’s practice, what should I focus on next?", "根据这周的练习，我接下来该重点练什么？")
    }
    openAgent(question: question)
  }
  func agentDismissed() {
    suggestedQuestion = nil
    agent.permissionScope = UUID()
    agent.search = false
    agent.keywords = ""
    agent.shareReviews = false
  }

  func openAgent(question: String? = nil) {
    suggestedQuestion = question
    presentingAgent = true
  }
  @Published var round: Round?
  @Published var agent = AgentSession()
  private(set) var base = [Material](), index = [String: Material](), terms = [String: String](),
    groups = [String: [String]]()
  private(set) var catalog = [Material]()
  var currentWord: (day:String, id:String)? {
    didSet { wordCache.cards = nil }
  }
  private(set) var first = [String: String]()
  private(set) var locked = false
  lazy var drive = StudySync(file: file)
  let file: URL
  init(file: URL? = nil) {
    self.file = file ?? URL.applicationSupportDirectory.appendingPathComponent("practice.json")
  }
  nonisolated static func resource(_ name: String) -> URL {
    Bundle.main.bundleURL.appendingPathComponent("Generated").appendingPathComponent(name)
  }
  func start() async {
    if ready { return }
    do {
      let path = Self.resource("library.json")
      let library = try await Task.detached(priority: .userInitiated) {
        try JSONDecoder().decode(Library.self, from: Data(contentsOf: path))
      }.value
      base = Editions.vocabulary(library.items) + Editions.lessons
      groups = library.groups
      if FileManager.default.fileExists(atPath: file.path) {
        data = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
      }
      #if DEBUG
        let flags = ProcessInfo.processInfo.arguments
        if flags.contains("-ui-testing"), flags.contains("-backlog-demo") {
          let day = Day.add(today,-8)
          data.plan = Plan(daily: 30, total: 230, reviewLimit: 200)
          for m in base.filter(\.isTerm).prefix(230) {
            data.attempts.append(Attempt(item:m.id, day:day, mode:.meaning, rating:1, title:m.title))
            data.memory[Memory.key(m.id,.meaning)] = Memory.project(m.id,.meaning,day,1,nil)
          }
        }
        if flags.contains("-ui-testing"), flags.contains("-long-word-demo") {
          let term = "interoperability"
          let line = "The designers checked interoperability by moving a complex document between applications and comparing every font, paragraph, illustration, annotation and embedded table with the original document."
          base = [Material(id:"单词/"+term,kind:.word,title:term,body:"互操作性，指两个或更多计算机系统之间交换数据并正确使用彼此所提供信息的能力。",hint:"the ability of systems, services and software to exchange data and to make practical use of the information they receive",example:line)]
        }
        if flags.contains("-ui-testing"), flags.contains("-entry-window") {
          let file = URL.cachesDirectory.appendingPathComponent("EntryAudit/window.json")
          let words = try JSONDecoder().decode([String].self, from: Data(contentsOf: file))
          data.plan.daily = 100
          data.plan.total = 15000
          data.lists = ["Window": words.map { "单词/" + $0 }]
          data.learner = LearningState(source: "list/Window")
        }
        if flags.contains("-ui-testing"), flags.contains("-word-study") {
          base = ["virus","grip","session"].compactMap { term in
            base.first { $0.kind == .word && $0.title == term }
          }
        }
        if flags.contains("-ui-testing") && flags.contains("-art-window") {
          let lines = flags.contains("-art-lines")
          let clips = flags.contains("-art-clips")
          let channels = flags.contains("-art-channels")
          let dir = URL.cachesDirectory.appendingPathComponent(lines ? "LinePreview" : channels ? "ChannelPreview" : clips ? "ClipPreview" : "ArtPreview")
          let ids = try JSONDecoder().decode([String].self,from:Data(contentsOf:dir.appendingPathComponent("ids.json")))
          data.plan.daily = 100
          data.plan.total = 15000
          var ordered = ids
          if lines, let i = flags.firstIndex(of:"-line-focus"), flags.indices.contains(i+1),
            let pos = ordered.firstIndex(of:"单词/" + flags[i+1]) {
            let id = ordered.remove(at:pos)
            ordered.insert(id,at:0)
          }
          data.lists = ["Window":ordered]
          data.learner = LearningState(source:"list/Window")
          Preferences.current.set(true,forKey:PhotoAgent.automatic)
          Preferences.current.set(true,forKey:WordPhotos.setting)
          Preferences.current.removeObject(forKey:Scenes.preference)
          let url = file.deletingLastPathComponent().appendingPathComponent(file.lastPathComponent + ".photos")
          try FileManager.default.copyItem(at:dir.appendingPathComponent("plan.json"),to:url)
          wordArt = await photoPlanner.read()
          if lines {
            data.plan.interest = "ai, software, product design, f1, startups"
            Preferences.current.set(true,forKey:Scenes.channelOptIn)
            let local = FileManager.default.fileExists(atPath:dir.appendingPathComponent("shelf.flag").path)
            Preferences.current.set(local ? SpokenArchive.allChoices.filter({$0 != "iShowSpeed" || flags.contains("-shelf-picker") || FileManager.default.fileExists(atPath:dir.appendingPathComponent("covers.flag").path)}) : SpokenArchive.choices.filter{$0 != "The Simpsons"},forKey:SpokenArchive.key)
            Preferences.current.removeObject(forKey:InkShelf.revision)
            if local && flags.contains("-shelf-picker") {
              let (_, version) = try await photoPlanner.installShelf(dir.appendingPathComponent("test.inkpack"))
              Preferences.current.set(version,forKey:InkShelf.revision)
            }
          }
          if lines || channels {
            Preferences.current.set("iShowSpeed, Friends",forKey:Scenes.preference)
          }
          if clips {
            let items = Array(SceneExamples.items.prefix(2))
            base = items + base
            data.plan.interest = SceneExamples.favorites.joined(separator:", ")
            Preferences.current.set(data.plan.interest,forKey:Scenes.preference)
            let originals = wordArt
            wordArt = [:]
            for m in items {
              let oldKey = WordPhotos.key(m,SceneExamples.favorites,today)
              wordArt[WordPhotos.key(m,interests,today)] = originals[oldKey]
            }
          }
        }
        if flags.contains("-ui-testing") && flags.contains("-scene-study") {
          let names = ["dropdown","cookie","permission","prototype"]
          let product = names.compactMap { title in base.first { $0.isTerm && $0.title == title } }
          let list = Array(product.prefix(1))+Array(SceneExamples.items.prefix(2))+Array(product.dropFirst())
          base = list + base.filter { m in !list.contains(where:{$0.id == m.id}) }
          data.plan.daily = 4
          data.plan.interest = "AI, product design, Friends, iShowSpeed"
          data.lists = ["Focus":list.map(\.id)]
          data.learner = LearningState(source:"list/Focus")
          Preferences.current.set(true,forKey:PhotoAgent.automatic)
          Preferences.current.set(true,forKey:WordPhotos.setting)
          Preferences.current.set("Friends, iShowSpeed",forKey:Scenes.preference)
        }
        if flags.contains("-ui-testing") && flags.contains("-photo-study") {
          let names = ["sketch","server","session","robot","prototype","virus","grip"]
          base = names.compactMap { title in base.first { $0.isTerm && $0.title == title } }
          data.plan.daily = 2
          data.plan.interest = "Formula 1, AI, product design"
          data.lists = ["Focus":base.map(\.id)]
          data.learner = LearningState(source:"list/Focus")
          if let grip = base.last {
            let day = Day.add(today,-4)
            data.attempts = [Attempt(item:grip.id,day:day,mode:.meaning,rating:2,title:grip.title)]
            data.memory[Memory.key(grip.id,.meaning)] = Memory.project(grip.id,.meaning,day,2,nil)
          }
          Preferences.current.set(true,forKey:PhotoAgent.automatic)
          Preferences.current.set(true,forKey:WordPhotos.setting)
        }
        if flags.contains("-ui-testing") && flags.contains("-tool-fixture") {
          tutor = Tutor(client: CourseFixtures.actions)
        }
        if flags.contains("-ui-testing") && flags.contains("-fixture-course") {
          tutor = Tutor(client: CourseFixtures.client)
          if flags.contains("-recall-day") { data.course = CourseFixtures.yesterday(today) }
        }
      #endif
      guard data.plan.personal?.valid != false else { throw Problem(tr("Invalid profile", "个人资料无效")) }
      if data.course != nil {
        var copy = data
        syncProfile(&copy)
        data = copy
      }
      rebuild()
      ready = true
    } catch {
      locked = true
      self.error =
        tr("Unable to open the library. Your data was left untouched.", "无法读取书库，原始数据已保留。") + " "
        + error.localizedDescription
    }
  }
  // Use the real list, blend, daily quota and time budget on a private projection.
  // No study events are written or published to the learner's store.
  func photoWindow() async -> [PhotoSlot] { await studyWindow(newLimit: 300) }
  func studyWindow(newLimit: Int? = nil) async -> [PhotoSlot] {
    let copy = Store(file:file)
    copy.data = data
    copy.today = today
    copy.index = index
    copy.catalog = catalog
    copy.terms = terms
    copy.groups = groups
    copy.first = first
    copy.currentWord = currentWord
    var seen = Set<String>()
    var slots = [PhotoSlot]()
    // Photo sourcing has a separate ceiling. Translations follow the learner’s quota.
    var newBudget = newLimit ?? catalog.count
    for offset in 0..<3 {
      copy.today = Day.add(today,offset)
      let planned = copy.reviewWords
      for card in planned {
        if seen.insert(card.item.id).inserted {
          slots.append(PhotoSlot(item:card.item,day:copy.today,review:true))
        }
      }
      var left = min(newBudget, copy.newSlots)
      while left > 0 {
        // Yield between rounds so the user can continue studying or change the plan.
        await Task.yield()
        if Task.isCancelled { return [] }
        let cards = copy.schedule.cards.prefix(left)
        guard !cards.isEmpty else { break }
        for card in cards {
          let m = card.item
          if seen.insert(m.id).inserted {
            slots.append(PhotoSlot(item:m,day:copy.today,review:false))
          }
          newBudget -= 1
          copy.first[m.id] = copy.today
          copy.data.attempts.append(Attempt(item:m.id,day:copy.today,mode:.meaning,rating:3,title:m.title))
          left -= 1
        }
      }
      // Only advance the projection. Never change the learner's actual due dates.
      for card in planned {
        copy.data.memory[card.id] = copy.project(card, 2)
      }
    }
    return slots
  }
  func rebuild() {
    defer { wordCache = WordQueueCache() }
    let ids = Set(data.materials.map(\.id))
    catalog = data.materials + base.filter { !ids.contains($0.id) }
    index = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    terms = [:]
    for m in catalog where m.isTerm { if terms[m.title.key] == nil { terms[m.title.key] = m.id } }
    for clip in data.clips ?? [] { index[clip.id] = clip.material }
    first = [:]
    for a in data.attempts where a.practiceOnly != true && (a.macCredit == nil || a.macCredit == .new) && index[a.item]?.isTerm == true {
      first[a.item] = min(a.day, first[a.item] ?? a.day)
    }
  }
  @discardableResult func save(_ archive: Archive, library: Bool = false) -> Bool {
    var next = archive
    guard next.plan.personal?.valid != false else {
      error = tr("Check the profile fields.", "请检查个人资料。")
      return false
    }
    if !library && (next.attempts.count > data.attempts.count ||
      (next.exerciseDays?[today] ?? 0) > (data.exerciseDays?[today] ?? 0) ||
      (next.live?.turns.count ?? 0) > (data.live?.turns.count ?? 0)) {
      var events = data.studyEvents ?? []
      events.append(Date())
      next.studyEvents = Array(events.suffix(4096))
    }
    if next.askID == data.askID, next.messages.last?.id != data.messages.last?.id,
      !next.messages.isEmpty {
      var history = next.askHistory ?? AskHistory()
      history.updated = Date()
      next.askHistory = history
    }
    if next.lastApplied != data.lastApplied {
      var history = next.askHistory ?? AskHistory()
      history.receiptOwner = next.lastApplied == nil ? nil : history.current
      next.askHistory = history
    }
    if next.course?.current?.preparedEarly == true {
      next.course?.reconcilePreview(today, due: due.count)
    }
    if let watch = next.learner?.watch, watch != next.plan.interest.clean {
      next.learner?.watch = nil
      next.learner?.refreshed = nil
    }
    guard !locked else { return false }
    do {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
      if data.plan.interest != next.plan.interest { stopFeed() }
      if data.learner?.blend?.primary != next.learner?.blend?.primary { stopRefill() }
      let newPhotos =
        next.plan.interest != data.plan.interest
        || data.course?.current?.packet?.title != next.course?.current?.packet?.title
        || next.course?.current?.id != data.course?.current?.id
      let created = library ? next.materials.filter { $0.kind != .word && index[$0.id] != $0 } : []
      // Adding a lookup or related expression must not replace the card beneath its sheet.
      let newlyQueued = Set(next.learner?.encountered ?? []).subtracting(learner.encountered)
      if data.plan != next.plan || learner.source != (next.learner?.source ?? "")
        || data.learner?.blend != next.learner?.blend || next.attempts.count != data.attempts.count {
        currentWord = nil
      } else if !newlyQueued.isEmpty, let firstCard = schedule.cards.first {
        currentWord = (today, firstCard.item.id)
      }
      let photoPlanChanged = library || data.plan != next.plan || data.learner?.source != next.learner?.source
        || data.learner?.blend != next.learner?.blend || data.learner?.minutes != next.learner?.minutes
        || data.learner?.known != next.learner?.known || data.lists != next.lists
      let entryPlanChanged = photoPlanChanged || data.learner?.encountered != next.learner?.encountered
      let photoProgress = next.attempts.count != data.attempts.count || next.memory != data.memory
      data = next
      publishForMac()
      drive.schedule()
      if library { rebuild() }
      if entryPlanChanged || photoProgress {
        prepareTranslations(replace: entryPlanChanged, progress: !entryPlanChanged)
      }
      if photoPlanChanged { prepareWordPhotos(replace:true) }
      else if photoProgress { prepareWordPhotos() }
      if newPhotos || !created.isEmpty { prepareLessonPhotos(created) }
      return true
    } catch {
      self.error = tr("Could not save. Please check available storage.", "无法保存，请检查可用空间。")
      return false
    }
  }
  @discardableResult func edit(_ change: (inout Archive) -> Void) -> Bool {
    var next = data
    change(&next)
    next.revision += 1
    syncProfile(&next)
    return save(next)
  }
  func bookmark(_ m: Material) {
    edit { if !$0.saved.insert(m.id).inserted { $0.saved.remove(m.id) } }
  }
  var quota: Int {
    let plan = data.plan
    if plan.end.isEmpty { return plan.daily }
    return plan.quota(first.count - learned, day: today)
  }
  var weakIDs: Set<String> {
    var ids = Set(data.memory.values.filter { $0.rating < 3 }.map(\.item))
    var seen = Set<String>()
    for a in data.attempts.reversed() where a.correct != nil {
      if seen.insert(a.item + "/" + a.mode.rawValue).inserted && a.correct == false { ids.insert(a.item) }
    }
    return ids
  }
  var canImport: Bool {
    (data.clips?.isEmpty ?? true) && data.live?.hasWork != true && (data.pastChats?.isEmpty ?? true)
      && (data.learner?.encountered.isEmpty ?? true) && data.course == nil && data.imported != true
      && data.messages.isEmpty && (data.askHistory?.previous.isEmpty ?? true) && data.attempts.isEmpty
      && data.memory.isEmpty
      && data.materials.isEmpty && data.notes.isEmpty && data.saved.isEmpty
      && data.completed.isEmpty && data.answers.isEmpty && data.undo == nil && data.pending == nil
  }
  var todayWords: [Material] {
    var seen = Set<String>()
    return data.attempts.reversed().compactMap { a in
      guard a.practiceOnly != true, first[a.item] == today, seen.insert(a.item).inserted else { return nil }
      return index[a.item]
    }
  }
  func notebook(_ items: [Material]) -> [TaskCard] {
    let weak = Dictionary(grouping: data.memory.values.filter { $0.rating < 3 }, by: \.item)
    return items.filter { $0.kind == .word }.flatMap { m -> [TaskCard] in
      guard let issues = weak[m.id] else { return [TaskCard(item: m, mode: .meaning)] }
      return issues.sorted { $0.mode.rawValue < $1.mode.rawValue }.map {
        TaskCard(item: m, mode: $0.mode.supports(m) ? $0.mode : .recall, scheduledMode: $0.mode)
      }
    }
  }
  var goalTopics: [String] {
    let goal = data.plan.goal.key
    guard !goal.isEmpty else { return data.plan.localTopics }
    let phrases: [([String], String)] = [
      (["面试", "interview"], "interviews"),
      (["职场", "工作", "会议", "business", "workplace", "meeting"], "business"),
      (["出差", "旅游", "旅行", "travel"], "travel"),
      (["考试", "雅思", "托福", "ielts", "toefl", "exam"], "exam practice"),
      (["介绍产品", "介绍自己的产品", "展示产品", "explain my product", "product demo", "产品演示"], "developer gtm"),
      (["开发者", "developer"], "developer conversations"), (["人工智能", "大模型", "llm"], "ai"),
      (["口语", "日常", "speak", "conversation"], "conversations"),
      (["篮球", "basketball"], "basketball"),
      (["音乐", "music"], "music"), (["健身", "fitness"], "fitness"),
      (["赛车", "formula one", "f1"], "f1"),
    ]
    let found = phrases.compactMap { words, topic in
      words.contains(where: { goal.contains($0) }) ? topic : nil
    }
    return (found.isEmpty ? [goal] : found) + data.plan.localTopics
  }
  var interests: [String] {
    let topics = data.plan.interest.key.components(
      separatedBy: CharacterSet(charactersIn: ",，、/;；")
    ).map(
      \.clean
    ).filter { !$0.isEmpty }
    var result = goalTopics + topics
    if !result.contains("f1"),
      result.contains(where: { raw in
        let topic = PhotoBrief.normalized(raw)
        return ["formula 1", "formula one", "f1", "一级方程式"].contains { PhotoBrief.has(topic, $0) }
      })
    {
      result.append("f1")
    }
    return result
  }
  func matches(_ m: Material, _ topics: [String], topicOnly: Bool = false) -> Bool {
    guard !topics.isEmpty else { return false }
    let label = (m.topic ?? "").lowercased()
    return topics.contains { t in
      if (["startups", "创业"].contains(t)
        && ["founder", "fundraising", "venture capital", "investor"].contains(m.title.key))
        || (["产品设计", "product design"].contains(t)
          && ["prototype", "sketch", "interface", "wireframe"].contains(m.title.key))
        || (["ai", "人工智能"].contains(t) && m.title.key == "latency")
      {
        return true
      }
      if label == "f1" && PhotoBrief.racing.dropLast().contains(where: { $0.1.contains(t) }) {
        return true
      }
      let tech = ["ai", "人工智能"].contains(t)
      if tech
        && [
          "agents and reasoning", "models and methods", "agent evals", "browser use",
          "neural networks", "browser agents", "agent evaluation", "developer gtm", "agent basics",
          "language and retrieval", "training and evaluation",
        ].contains(label)
      {
        return true
      }
      let key =
        [
          "篮球": "basketball", "健身": "fitness", "音乐": "music", "人工智能": "ai", "体育": "sports",
          "面试": "interviews", "职场": "business", "工作": "at work", "旅游": "travel", "旅行": "travel",
          "开发者": "developer", "口语": "conversations", "软件": "software", "教育": "education",
          "赛车": "f1", "formula one": "f1", "formula 1": "f1", "一级方程式": "f1", "创业": "startups",
          "产品设计": "product design", "迈凯伦": "mclaren", "红牛": "red bull", "梅赛德斯": "mercedes",
          "维斯塔潘": "verstappen",
        ][t] ?? t
      func hasTopic(_ text: String) -> Bool {
        guard text.localizedCaseInsensitiveContains(key) else { return false }
        if key.count > 3 || !key.allSatisfy({ $0.isASCII }) { return true }
        return text.lowercased().split { !$0.isLetter && !$0.isNumber }.contains(Substring(key))
      }
      return hasTopic(label)
        || (!topicOnly && (hasTopic(m.title) || (m.kind != .word && hasTopic(m.body))))
    }
  }
  func pick(_ kind: Kind) -> Material? {
    if kind == .reading, let m = pendingMacReading { return m }
    let topics = interests
    let all = catalog.filter { $0.kind == kind }
    let unread = all.filter { kind == .word ? !data.completed.contains($0.id) : !finishedReading($0) }
    let goals = goalTopics
    if let specific = unread.first(where: {
      $0.topic?.key == data.plan.interest.key && !data.plan.interest.clean.isEmpty
    }) {
      return specific
    }
    return unread.first { matches($0, goals, topicOnly: true) } ?? unread.first {
      matches($0, topics, topicOnly: true)
    } ?? unread.first {
      matches($0, topics)
    } ?? unread.first ?? all.first
  }
  func listMembers(_ key: String) -> [Material] {
    (data.lists?[String(key.dropFirst(5))] ?? []).compactMap { index[$0] }
  }
  var newCards: [TaskCard] { schedule.cards }
  func newCards(in list: String) -> [TaskCard] {
    let limit = max(0, min(10, quota - learned))
    guard limit > 0 else { return [] }
    let topics = interests
    let pool: [Material]
    if list.isEmpty, let mac = data.mac {
      let scheduled = mac.day == today ? mac.focus.compactMap { index[$0] } : []
      pool = scheduled + base
    } else if list.hasPrefix("list/") {
      pool = listMembers(list)
    } else if let group = groups[list] {
      pool = group.compactMap { terms[$0.key].flatMap { index[$0] } }
    } else if list == "personal" {
      pool = data.materials
    } else {
      pool = catalog
    }
    let known = learner.known
    let candidates = pool.lazy.filter {
      $0.isTerm && self.first[$0.id] == nil && !known.contains($0.id)
    }
    var chosen = [TaskCard]()
    var seen = Set<String>()
    func add(_ m: Material) {
      if seen.insert(m.id).inserted { chosen.append(TaskCard(item: m, mode: .meaning)) }
    }
    if (list.isEmpty || list == "personal"), let currentWord, currentWord.day == today,
      let held = index[currentWord.id], held.isTerm, !known.contains(held.id), first[held.id] == nil,
      list.isEmpty || data.materials.contains(where: { $0.id == held.id }) {
      add(held)
      if chosen.count == limit { return chosen }
    }
    if !topics.isEmpty && list.isEmpty {
      let goals = goalTopics
      if goals.isEmpty {
        let focus = [
          "f1": "grip", "formula one": "grip", "赛车": "grip", "formula 1": "grip",
          "startups": "founder", "创业": "founder", "product design": "prototype",
          "产品设计": "prototype",
          "ai": "latency", "人工智能": "latency",
        ]
        for term in topics {
          let racing = PhotoBrief.racing.dropLast().contains { $0.1.contains(term) }
          guard let title = focus[term] ?? (racing ? "grip" : nil) else { continue }
          if let id = terms[title], let m = index[id], m.isTerm, first[id] == nil,
            !known.contains(id)
          {
            add(m)
            if chosen.count == limit { return chosen }
          }
        }
      }
      if !goals.isEmpty {
        for m in candidates where matches(m, goals, topicOnly: true) {
          add(m)
          if chosen.count == max(1, limit / 2) { break }
        }
      }
      if chosen.count >= limit { return chosen }
      for m in candidates where matches(m, topics) {
        add(m)
        if chosen.count == limit { return chosen }
      }
    }
    if chosen.count >= limit { return chosen }
    for m in candidates {
      add(m)
      if chosen.count == limit { break }
    }
    return chosen
  }
  func startRound(_ cards: [TaskCard]) {
    if cards.isEmpty {
      error = tr("No matching exercises. Try another group.", "没有匹配的练习，请更换范围。")
      return
    }
    round = Round(cards: Array(cards.prefix(10)), remaining: Array(cards.dropFirst(10)))
  }
  func project(_ card: TaskCard, _ rating: Int) -> Memory {
    Memory.project(card.item.id, card.skill, today, rating, data.memory[card.id])
  }
  func record(
    _ card: TaskCard, _ rating: Int, question: String, response: String?, answer: String,
    correct: Bool?
  ) -> Bool {
    let m = card.item
    guard m == index[m.id] else {
      error = tr("This material changed. Reopen the exercise.", "材料已更改，请重新打开练习。")
      return false
    }
    let memory = project(card, rating)
    let ok = edit {
      $0.learner?.encountered.removeAll { $0 == m.id }
      $0.memory[card.id] = memory
      $0.attempts.append(
        Attempt(
          item: m.id, day: today, mode: card.mode, rating: rating, title: m.title,
          question: question, response: response, answer: answer, correct: correct))
    }
    if ok && m.isTerm && first[m.id] == nil {
      first[m.id] = today
      wordCache = WordQueueCache()
    }
    return ok
  }
  func validate(_ batch: Batch, generated: Bool) throws {
    guard batch.revision == data.revision,
      !batch.items.isEmpty || batch.plan != nil || batch.change != nil,
      batch.items.count <= 40, batch.plan?.valid != false,
      Set(batch.items.map(\.id)).count == batch.items.count
    else {
      throw Problem(tr("The plan or library changed. Request a fresh draft.", "计划或书库已有变动，请重新生成草稿。"))
    }
    var names = Set<String>()
    for m in batch.items {
      try m.validate(generated: generated)
      if let old = index[m.id],
        old.kind != m.kind || (old.kind == .word && old.title.key != m.title.key)
      {
        throw Problem(tr("Cannot change an existing word’s identity.", "无法把已有词条替换成另一个词。"))
      }
      guard names.insert(m.kind.rawValue + "/" + m.title.key).inserted else {
        throw Problem(tr("Duplicate in draft.", "草稿存在重复内容。"))
      }
      if m.isTerm, let same = terms[m.title.key], same != m.id {
        throw Problem(
          tr("Already in your vocabulary. Edit the existing entry.", "词库中已有此词，请编辑原词条。") + " "
            + m.title)
      }
      if m.kind != .word,
        catalog.contains(where: {
          $0.kind == m.kind && $0.title.key == m.title.key && $0.id != m.id
        })
      {
        throw Problem(tr("That title already exists.", "标题已存在。"))
      }
    }
  }
  @discardableResult func apply(_ batch: Batch, fromAgent: Bool) -> Bool {
    if batch.change != nil { return stageResult(batch, fromAgent: fromAgent) }
    guard !fromAgent || data.pending == batch else { return false }
    do { try validate(batch, generated: fromAgent) } catch {
      self.error = error.localizedDescription
      return false
    }
    var next = data
    next.revision += 1
    if fromAgent {
      next.undo = Undo(
        revision: next.revision, materials: data.materials, plan: data.plan, answers: data.answers,
        completed: data.completed, ids: batch.items.map(\.id), lists: data.lists)
      let words = batch.items.filter { $0.kind == .word }
      if words.count > 1, let first = words.first {
        let label = String(
          (first.topic?.clean.isEmpty == false ? first.topic! : first.title).prefix(80))
        if next.lists == nil { next.lists = [:] }
        var name = label
        var n = 1
        while next.lists?[name] != nil {
          n += 1
          name = label + " " + String(n)
        }
        next.lists?[name] = words.map(\.id)
      }
      next.pending = nil
      next.lastApplied = batch.id
    }
    if let p = batch.plan {
      next.plan = p
      syncProfile(&next)
    }
    for m in batch.items where m.kind != .word {
      if let old = index[m.id], old.body != m.body || old.quiz != m.quiz {
        next.answers.removeValue(forKey: m.id)
        next.completed.remove(m.id)
      }
    }
    next.materials =
      batch.items + next.materials.filter { old in !batch.items.contains { $0.id == old.id } }
    return save(next, library: true)
  }
  func undo() {
    guard let u = data.undo, u.revision == data.revision, u.backup == nil || u.backup?.day == today
    else {
      error = tr(
        "New activity since this change. Undo is disabled to protect your work.",
        "此后已有新的学习记录或编辑，为保护数据无法撤销。")
      return
    }
    var next = data
    if let b = u.backup {
      next.course = b.course
      next.learner = b.state
      next.messages.append(
        Message(
          user: false, text: tr("Undone. Your previous plan is back.", "已撤销，已恢复之前的安排。"),
          localOnly: true))
    }
    next.materials = u.materials
    next.lists = u.lists
    next.plan = u.plan
    next.answers = u.answers
    next.completed = u.completed
    next.undo = nil
    next.revision += 1
    next.lastApplied = nil
    _ = save(next, library: true)
  }
  func restoreStudy(_ archive:Archive, revision:Int) -> Bool {
    guard ready, !locked, data.revision == revision, round == nil, !presentingAgent,
      archive.plan.valid, data.revision < Int.max - 1, archive.revision < Int.max - 1 else {return false}
    do {
      try drive.preserve(data)
      var next = archive
      next.plan.personal = data.plan.personal
      next.studyEvents = data.studyEvents
      next.messages = data.messages
      next.askHistory = data.askHistory
      next.live = data.live
      next.pastChats = data.pastChats
      next.pending = nil
      next.undo = nil
      next.lastApplied = nil
      next.revision = max(data.revision,next.revision) + 1
      stopFeed()
      stopRefill()
      if coachJob != nil {cancelCoach()}
      currentWord = nil
      stopWordPhotos()
      guard save(next, library:true) else {return false}
      rebuild()
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  func importStudy(_ raw: Data) throws {
    guard canImport, raw.count <= 25_000_000
    else {
      throw Problem(tr("Import is available only before your first activity.", "只能在首次学习前导入。"))
    }
    var a = try JSONDecoder().decode(Archive.self, from: raw)
    let bad = Problem(tr("Invalid study file. Nothing was imported.", "学习文件无效，未导入。"))
    guard a.learner == nil, a.course == nil, a.plan.valid, a.pending == nil, a.undo == nil,
      a.live == nil, a.pastChats == nil, a.clips == nil, a.exampleTopic == nil,
      a.messages.isEmpty, a.askHistory == nil,
      a.revision == 1,
      Set(a.materials.map(\.id)).count == a.materials.count
    else { throw bad }
    var ids = index
    for m in a.materials {
      try m.validate()
      if let old = ids[m.id] {
        guard m.kind == old.kind, m.kind != .word || m.title.key == old.title.key else { throw bad }
      } else if m.isTerm, terms[m.title.key] != nil {
        throw bad
      }
      ids[m.id] = m
    }
    for (k, r) in a.memory {
      guard ids[r.item] != nil, k == Memory.key(r.item, r.mode), Day.date(r.due) != nil,
        (1...3).contains(r.rating),
        [r.state, r.prior].compactMap({ $0 }).allSatisfy({
          (0.001...1e9).contains($0.s) && (1...10).contains($0.d) && Day.date($0.day) != nil
        })
      else { throw bad }
    }
    guard
      a.attempts.allSatisfy({
        ids[$0.item] != nil && (1...3).contains($0.rating) && Day.date($0.day) != nil
      }), Set(a.attempts.map(\.id)).count == a.attempts.count
    else { throw bad }
    for (k, values) in a.answers {
      guard let qs = ids[k]?.quiz, values.count <= qs.count,
        values.allSatisfy({ (0...2).contains($0) })
      else { throw bad }
    }
    guard
      (a.lists ?? [:]).values.allSatisfy({ group in
        !group.isEmpty && group.allSatisfy { ids[$0]?.kind == .word }
      }),
      (a.exerciseDays ?? [:]).allSatisfy({
        Day.date($0.key) != nil && (0...100000).contains($0.value)
      }),
      a.saved.allSatisfy({ ids[$0] != nil }), a.notes.keys.allSatisfy({ ids[$0] != nil }),
      a.completed.allSatisfy({ ids[$0] != nil })
    else { throw bad }
    // An export's revision describes the file format. Never reuse it as a local change token.
    a.revision = data.revision + 1
    if data.plan != Plan() {
      a.plan.goal = data.plan.goal
      a.plan.level = data.plan.level
      a.plan.interest = data.plan.interest
    }
    a.plan.personal = data.plan.personal
    a.studyEvents = data.studyEvents
    a.imported = true
    if !save(a, library: true) { throw bad }
  }
}

enum LearningPage: String, CaseIterable {
  case vocabulary, practice, live, notebook, library, progress
  var title: String {
    switch self {
    case .vocabulary: return tr("Vocabulary", "词汇")
    case .practice: return tr("Practice", "练习")
    case .live: return "Live Chat"
    case .notebook: return tr("Notebook", "笔记本")
    case .library: return tr("Library", "书库")
    case .progress: return tr("Progress", "进度")
    }
  }
  var icon: String {
    switch self {
    case .vocabulary: return "character.book.closed"
    case .practice: return "play.circle"
    case .live: return "bubble.left.and.bubble.right"
    case .notebook: return "book.closed"
    case .library: return "books.vertical"
    case .progress: return "chart.bar.fill"
    }
  }
}

enum ShelfFocus: Hashable {
  case read, listen, words, notebook, all
  var question: String {
    switch self {
    case .read: return tr("Write a short reading at my level.", "按我的水平写一篇短文。")
    case .listen:
      return tr("Create a short listening lesson with three questions.", "生成一段听力材料，配三道题。")
    case .words: return tr("Build a word list around one of my interests.", "按我的兴趣整理一份词表。")
    case .notebook: return tr("How can I review my notes more effectively?", "怎样复习笔记更有效？")
    case .all: return tr("Create a short reading about one of my interests.", "按我的兴趣生成一篇短文。")
    }
  }
}

extension Store {
  func vocabularyQuestion(_ m: Material?) -> String {
    guard let w = m?.title, w.count <= 18 else { return tr("Plan my next lesson", "安排下一课") }
    switch w.key {
    case "latency": return tr("How do I explain latency?", "如何用英语解释延迟？")
    case "grip": return tr("What does “lose grip” mean?", "lose grip 是什么意思？")
    case "pitch": return tr("What makes a pitch clear?", "怎样清楚地介绍产品？")
    case "sketch": return tr("Is a sketch a prototype?", "草图就是原型吗？")
    default: return tr("How do I use “\(w)”?", "怎么用 \(w)？")
    }
  }
}

extension Store {
  static let translationSetting = "prepareEntryTranslations"
  var preparesTranslations: Bool {
    Preferences.current.object(forKey: Self.translationSetting) as? Bool ?? true
  }

  func prepareTranslations(replace: Bool = false, progress: Bool = false) {
    guard ready else { return }
    #if DEBUG
    let args = ProcessInfo.processInfo.arguments
    if args.contains("-ui-testing") && !args.contains("-entry-window") { return }
    if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil && !args.contains("-entry-window") { return }
    #endif
    if replace || !preparesTranslations || entryDay != today {
      entryWorker?.cancel()
      entryToken = UUID()
      entryWorker = nil
      entryFollowUp = false
      translationStatus = ""
    }
    guard preparesTranslations else { return }
    if entryWorker != nil {
      if progress { entryFollowUp = true }
      return
    }
    guard ExampleLibrary.configured || !Vault.get("DeepSeek").isEmpty else {
      translationStatus = tr("Set up DeepSeek in Ask to translate.", "请在 Ask 中设置 DeepSeek。")
      return
    }
    let token = UUID()
    entryToken = token
    entryDay = today
    entryWorker = Task(priority: .utility) { [weak self] in
      guard let self else { return }
      defer {
        if entryToken == token {
          entryWorker = nil
          if entryFollowUp {
            entryFollowUp = false
            prepareTranslations(progress: true)
          }
        }
      }
      do {
        if progress { try await Task.sleep(for: .seconds(2)) }
        try Task.checkCancellation()
        translationStatus = tr("Checking the next three days…", "正在检查未来三天的词条…")
        let slots = await studyWindow()
        try Task.checkCancellation()
        // Include the actual caption selected for the learner, alongside the lesson examples.
        var captions = photoExamples
        if WordPhotos.enabled {
          for slot in slots where !slot.review && captions[slot.item.id] == nil {
            if let line = realLine(slot.item)?.studySentence { captions[slot.item.id] = line }
          }
        }
        let cards = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let builtIn = Set(slots.map(\.item).filter {
          guard let card = cards[$0.id] else { return false }
          return card.body == $0.body && card.hint == $0.hint && card.example == $0.example
        }.map(\.id))
        let pages = try await EntryPreparation.pages(slots, captions: captions, builtIn: builtIn)
        try Task.checkCancellation()
        let n = pages.count
        if n == 0 {
          translationStatus = tr("No words scheduled.", "未来三天没有待学词汇。")
          return
        }
        translationStatus = tr("Preparing translations for \(n) words…", "正在为 \(n) 个词准备译文…")
        let remaining = try await EntryPreparation.run(pages, tutor: tutor)
        try Task.checkCancellation()
        guard token == entryToken else { return }
        entryRevision += 1
        translationStatus = remaining == 0
          ? tr("Translations ready for \(n) words", "\(n) 个词的译文已备好")
          : tr("\(remaining) translations left. Will resume on return.", "还差 \(remaining) 条译文，下次打开会继续。")
      } catch {
        if token == entryToken && !Task.isCancelled {
          translationStatus = tr("Saved your progress. Will retry on return.", "已保存进度，下次打开会重试。")
        }
      }
    }
  }
}

extension Store {
  // Save both sides together. Switching conversations doesn't change the learning revision.
  @discardableResult func openAsk(_ id: String? = nil) -> Bool {
    guard agent.status.isEmpty, data.pending == nil else { return false }
    if id == data.askID { return true }
    var next = data
    var history = next.askHistory ?? AskHistory()
    let destination: AskConversation
    if let id {
      guard let index = history.previous.firstIndex(where: { $0.id == id }) else { return false }
      destination = history.previous.remove(at: index)
    } else {
      destination = AskConversation(id: UUID().uuidString, messages: [])
    }
    if !next.messages.isEmpty { history.previous.insert(next.activeAsk, at: 0) }
    history.current = destination.id
    history.title = destination.title
    history.updated = destination.updated
    next.messages = destination.messages
    next.askHistory = history
    let old = data.askID
    let keepDraft = !data.messages.isEmpty
    guard save(next) else { return false }
    agent.changeConversation(from: old, to: destination.id, preserve: keepDraft)
    suggestedQuestion = nil
    return true
  }

  @discardableResult func renameAsk(_ id: String, to name: String) -> Bool {
    guard !name.clean.isEmpty else { return false }
    var next = data
    var history = next.askHistory ?? AskHistory()
    let title = String(name.clean.prefix(80))
    if id == next.askID && !next.messages.isEmpty { history.title = title }
    else if let index = history.previous.firstIndex(where: { $0.id == id }) {
      history.previous[index].title = title
    } else { return false }
    next.askHistory = history
    return save(next)
  }

  @discardableResult func deleteAsk(_ id: String) -> Bool {
    var next = data
    var history = next.askHistory ?? AskHistory()
    let active = id == next.askID
    if active {
      guard agent.status.isEmpty else { return false }
      next.messages = []
      next.pending = nil
      history.current = UUID().uuidString
      history.updated = nil
      history.title = nil
    } else {
      guard let index = history.previous.firstIndex(where: { $0.id == id }) else { return false }
      history.previous.remove(at: index)
    }
    next.askHistory = history
    guard save(next) else { return false }
    agent.drafts[id] = nil
    if active {
      agent.changeConversation(from: id, to: history.current, preserve: false)
      suggestedQuestion = nil
    }
    return true
  }
}
