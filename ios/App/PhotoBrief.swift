import Foundation

enum Editions {
  static let root = Bundle.main.bundleURL.appendingPathComponent("Editorial")
  static func read<T: Decodable>(_ name: String) -> [T] {
    guard let data = try? Data(contentsOf: root.appendingPathComponent(name + ".json")) else {
      return []
    }
    return (try? JSONDecoder().decode([T].self, from: data)) ?? []
  }
  static func vocabulary(_ original: [Material]) -> [Material] {
    // Keep the original IDs and scheduling history. A general dictionary's
    // first sense can be very different from the usage in a lesson.
    let hints = [
      "单词/virus": "a tiny infectious agent that can multiply only inside living cells",
      "单词/grip": "how well the tyres hold the road",
      "单词/founder": "someone who starts a company or organisation",
      "单词/prototype": "an early model built to test a design",
    ]
    var items = original
    for i in items.indices {
      if items[i].id == "单词/virus" && items[i].firstExample.clean.isEmpty {
        items[i].example = "I caught a virus on the flight home."
      }
      if let hint = hints[items[i].id] { items[i].hint = hint }
    }
    return items
  }
  static let lessons: [Material] = read("stories")
  static let credits: [PhotoCredit] = read("season") + read("credits")
}

struct PhotoCredit: Codable, Equatable, Identifiable, Sendable {
  var id, author, license, licenseURL, source, title, date, subject, filename: String
  var focusX, focusY: Double
  var focalScale: Double?
  var detail: String?
  var caption: String {
    [title, date, author, license].filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

// Only terms in this public vocabulary may reach Commons. Never send a passage, prompt,
// learner profile, imported file name, generated URL, review history or voice transcript.
struct PhotoBrief: Codable, Hashable, Sendable {
  var subject: String
  var search: String
  var year: Int?
  var preferred: String
  var cue = ""
  var archivePreview = false
  var localOnly = false
  var requiredTitle = ""
  static let cars = [
    2026: ["mclaren": "McLaren MCL40", "mercedes": "Mercedes W17", "red-bull": "Red Bull RB22"]
  ]
  static func raceYear(_ text: String, through year: Int) -> Int? {
    let subject =
      #"(?:f1|formula one|formula 1|grand prix|mclaren|mercedes|red bull|verstappen|ferrari|赛季|大奖赛)"#
    let number = #"(?:19[5-9]\d|20\d\d)"#
    let pattern =
      "(?:\\b" + subject + "\\s+(?:in\\s+)?" + number + "\\b|\\b" + number + "\\s*" + subject
      + "|\\b" + number + " season\\b)"
    guard let r = text.range(of: pattern, options: .regularExpression),
      let n = text[r].range(of: number, options: .regularExpression),
      let y = Int(text[n]), y <= year
    else { return nil }
    return y
  }
  var cacheKey: String {
    [subject, search, preferred, cue, year.map(String.init) ?? ""].joined(separator: "|")
      + (requiredTitle.isEmpty ? "" : "|word:" + requiredTitle)
  }
  // Explicit additions are entered in the photo settings only, never copied
  // from a generated prompt, a learner profile or an imported document.
  static let publicTopics = "approvedPublicPhotoTopics"
  static func approved(_ raw: String) -> [String] {
    Array(
      raw.components(separatedBy: CharacterSet(charactersIn: ",，、")).map { $0.key }.filter {
        (3...48).contains($0.count)
          && $0.range(of: #"^[\p{L}]+(?: [\p{L}]+){0,4}$"#, options: .regularExpression) != nil
      }.prefix(12))
  }
  static let topics: [(String, String, String, [String])] = [
    (
      "design", "industrial design sketch", "design1",
      [
        "product design", "user interface", "prototype", "prototypes", "prototyping", "wireframe",
        "sketch", "user experience", "ux design", "产品设计", "交互设计", "原型设计", "界面设计",
      ]
    ),
    ("robot", "humanoid robot", "model2", ["humanoid", "robotics", "robot", "机器人"]),
    (
      "ai", "data center servers", "chip0",
      [
        "ai", "llm", "machine learning", "language model", "neural networks",
        "artificial intelligence", "chatgpt", "browser agents", "agent evaluation", "browser use",
        "agent basics", "developer gtm", "agent evals", "data centre", "data center", "latency",
        "inference", "prompt caching", "deepseek", "人工智能", "大模型", "神经网络",
      ]
    ),
    (
      "startup", "startup team meeting", "startup3",
      [
        "startup", "startups", "venture capital", "founder", "founders", "entrepreneurship",
        "product demo", "pitch deck", "fundraising", "customer discovery", "entrepreneur", "创业",
        "创始人", "融资",
      ]
    ),
    (
      "travel", "passenger train", "",
      ["commute", "railway", "train station", "last train", "trains", "通勤", "列车", "火车"]
    ),
    ("music", "concert piano", "", ["piano", "钢琴"]),
    ("concert", "live concert", "", ["music", "concert", "音乐"]),
    ("sport", "basketball game", "", ["basketball", "篮球", "nba"]),
    ("tennis", "tennis match", "", ["tennis", "网球"]),
    ("water", "sailing yacht", "", ["sail", "sailing", "sailboat", "sailboats", "帆船", "航海"]),
    ("space", "rocket launch", "", ["rocket", "spacex", "航天", "火箭"]),
    ("football", "football match", "", ["soccer", "football", "足球"]),
    ("running", "marathon running", "", ["marathon", "马拉松"]),
    ("camera", "film camera", "", ["photography", "film camera", "摄影"]),
    ("cafe", "espresso coffee", "", ["coffee", "espresso", "咖啡"]),
    ("bike", "road cycling", "", ["cycling", "自行车"]),
    ("plane", "airliner", "", ["airliner", "airplane", "aviation", "飞机", "航空"]),
    ("books", "library books", "", ["literature", "bookstore", "novel", "文学", "书店"]),
    ("sea", "coral reef", "", ["coral reef", "scuba diving", "潜水"]),
    (
      "work", "business meeting", "startup5",
      ["business meeting", "at work", "team meeting", "workplace", "工作会议"]
    ),
  ]
  static let racing: [(String, [String])] = [
    ("max-verstappen", ["max verstappen", "verstappen", "维斯塔潘", "维斯塔彭", "维斯塔本", "维斯塔盘", "维斯塔班"]),
    ("mclaren", ["mclaren", "mcl40", "迈凯伦", "麦克拉伦", "piastri", "norris", "诺里斯", "皮亚斯特里"]),
    ("mercedes", ["mercedes", "w17", "梅赛德斯", "奔驰车队", "银箭", "russell", "antonelli", "拉塞尔", "安东内利"]),
    ("red-bull", ["red bull", "redbull", "rb22", "红牛车队", "红牛赛车", "红牛"]),
    ("ferrari", ["ferrari", "法拉利", "hamilton", "leclerc"]),
    (
      "f1",
      [
        "formula 1", "formula one", "f1", "motor racing", "formula racing", "formula one car",
        "racing", "race car", "grand prix", "赛车", "一级方程式", "pit crew",
        "pit stop", "tyre strategy", "pit lane",
      ]
    ),
  ]
  static func has(_ text: String, _ token: String) -> Bool {
    if !text.contains(token) { return false }
    if !token.allSatisfy(\.isASCII) { return true }
    return text.range(
      of: "(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for: token) + "(?![a-z0-9])",
      options: .regularExpression) != nil
  }
  static func normalized(_ text: String) -> String {
    text.lowercased().replacingOccurrences(of: "[-_–]+", with: " ", options: .regularExpression).key
  }
  static func plan(
    topic: String, context: String, interests: [String] = [], day: String = Day.key(),
    hint: String? = nil
  ) -> PhotoBrief? {
    let content = normalized(String(context.prefix(2600)))
    let label = normalized(topic)
    let year = Int(day.prefix(4)) ?? Day.calendar.component(.year, from: Date())
    let clues =
      [content, label, normalized(String((hint ?? "").prefix(120)))]
      + interests.prefix(12).map(normalized)
    let f1Context = clues.prefix(2).joined(separator: " ")
    let motor = racing.last!.1.contains { has(f1Context, $0) }
    for text in clues where !text.isEmpty {
      let matched = racing.filter { pair in pair.1.contains { has(text, $0) } }
      if var entity = matched.first?.0 {
        if !motor && ["mercedes", "red-bull", "mclaren"].contains(entity)
          && [
            "energy drink", "drink", "amg gt", "road car", "suv", "sedan", "supercar", "饮料", "跑车",
          ].contains(where: text.contains)
        {
          return nil
        }
        let specific = matched.filter { $0.0 != "f1" }
        if specific.count > 1,
          let first = specific.compactMap({ (name, terms) -> (String, String.Index)? in
            terms.compactMap { text.range(of: $0)?.lowerBound }.min().map { (name, $0) }
          }).min(by: { $0.1 < $1.1 })
        {
          entity = first.0
        }
        let historical =
          racing.contains(where: { $0.1.contains(where: { has(f1Context, $0) }) })
          ? raceYear(f1Context, through: year) : nil
        let season = historical ?? year
        if entity == "f1" {
          // A general F1 lesson may follow a more specific public preference.
          let rotate = ["red-bull", "mclaren", "mercedes", "red-bull"]
          let focused = clues.dropFirst().compactMap { part in
            racing.dropLast().first { pair in pair.1.contains { has(part, $0) } }?.0
          }.first
          let scene: String?
          if has(content, "pit stop") || has(content, "pit lane") {
            scene = "mercedes"
          } else if has(content, "pace") || has(content, "wet tyres") {
            scene = "mclaren"
          } else if has(content, "grip") {
            scene = "red-bull"
          } else {
            scene = nil
          }
          entity = focused ?? scene ?? rotate[(Int(day.suffix(2)) ?? 0) % 4]
        }
        var name = [
          "red-bull": "Red Bull Racing", "max-verstappen": "Max Verstappen", "mercedes": "Mercedes",
          "mclaren": "McLaren", "ferrari": "Ferrari",
        ][entity]!
        var seed =
          ["mclaren", "mercedes", "red-bull"].contains(entity) ? entity + "-zandvoort" : entity
        if entity == "mercedes" && (has(content, "pit stop") || has(content, "pit lane")) {
          seed = "mercedes-shanghai"
        }
        let drivers: [(String, String, String)] = [
          ("piastri", "Oscar Piastri", "piastri-shanghai"), ("norris", "Lando Norris", "mclaren"),
          ("russell", "George Russell", "mercedes-zandvoort"),
          ("antonelli", "Kimi Antonelli", "antonelli-zandvoort"),
          ("hamilton", "Lewis Hamilton", ""), ("leclerc", "Charles Leclerc", ""),
        ]
        let team =
          [
            "mclaren": ["piastri", "norris"], "mercedes": ["russell", "antonelli"],
            "ferrari": ["leclerc", "hamilton"],
          ][entity] ?? []
        let cited = drivers.filter { team.contains($0.0) && has(text, $0.0) }
        let driver = cited.count == 1 ? cited.first : nil
        if cited.count > 1 && entity == "mercedes" { seed = "mercedes-duo" }
        if let driver {
          if !motor && !has(text, driver.1.key) && !text.contains("mclaren")
            && !text.contains("mercedes") && !text.contains("ferrari")
          {
            continue
          }
          name = driver.1
          seed = driver.2
        }
        let query = driver == nil ? cars[season]?[entity] : nil
        return PhotoBrief(
          subject: entity, search: query ?? "\(name) \(season) Grand Prix", year: season,
          preferred: seed, cue: driver?.0 ?? "",
          archivePreview: historical == nil && day < "\(year)-03-01",
          localOnly: historical != nil && season != year)
      }
      let custom = approved(Preferences.current.string(forKey: publicTopics) ?? "")
      if let query = custom.first(where: { has(text, $0) }) {
        return PhotoBrief(subject: "custom", search: query, preferred: "")
      }
      if let (subject, search, id, _) = topics.first(where: { $0.3.contains { has(text, $0) } }) {
        let alt = ["design": "design8", "startup": "startup0"]
        let image =
          (content.contains("tap") || content.contains("customer")) ? alt[subject] ?? id : id
        return PhotoBrief(subject: subject, search: search, preferred: image)
      }
    }
    return nil
  }
  static func hiddenKey(_ item: Material) -> String { "hideWordPhoto." + item.id }

  // Only send public search terms. Use the definition and displayed example
  // locally to veto other senses, including those on imported cards.
  static func illustration(for item: Material, day: String) -> PhotoBrief? {
    guard item.isTerm else { return nil }
    let term = normalized(item.title)
    let definition = normalized(String(item.body.prefix(300)))
    let line = normalized(item.firstExample)
    guard line.isEmpty || has(line, term) else { return nil }
    let evidence = definition + " " + line
    func mentions(_ terms: [String], in text: String) -> Bool {
      terms.contains { has(text, $0) }
    }
    let racingSense = mentions(
      ["tyre", "tyres", "tire", "tires", "race car", "racing", "f1", "formula one", "轮胎", "赛车"],
      in: evidence)
    switch term {
    case "grip":
      guard !line.isEmpty,
        !mentions(["a grip", "grip on reality", "grip on the", "his grip", "her grip", "grip the",
          "handle", "hand", "cup", "握住", "把手", "控制权", "掌握"], in: evidence),
        mentions(["traction", "抓地", "附着力", "hold the road", "road holding"], in: definition),
        racingSense || (item.topic?.key == "f1" && mentions(
          ["track", "corner", "asphalt", "surface", "road", "赛道"], in: line))
      else { return nil }
      return plan(topic: "F1", context: term, day: day)
    case "pit stop", "pit lane":
      guard racingSense || mentions(["pit crew", "进站", "维修区", "换胎"], in: evidence),
        !mentions(["restroom", "coffee", "bathroom", "snack", "gas station"], in: line)
      else { return nil }
      var brief = plan(topic: "F1", context: term, day: day)
      if term == "pit stop" { brief?.preferred = "" }
      brief?.requiredTitle = term
      brief?.search += " " + term
      return brief
    case "max verstappen", "race car":
      return plan(topic: "F1", context: term, day: day)
    case "rocket":
      guard mentions(["火箭", "launch", "space", "spacecraft", "orbit"], in: evidence),
        !mentions(["rocket to", "prices", "stocks", "shares", "飙升", "暴涨"], in: evidence)
      else { return nil }
    case "piano":
      guard mentions(["钢琴", "keys", "instrument", "play", "plays", "played"], in: evidence),
        !mentions(["quietly", "softly", "轻声", "弱奏"], in: evidence) else { return nil }
    case "coffee", "espresso":
      guard !mentions(["table", "color", "colour", "brown", "咖啡色", "茶几"], in: evidence)
      else { return nil }
    case "robot":
      guard !mentions(["like a robot", "like an", "mechanically", "机械地"], in: evidence)
      else { return nil }
    case "sailboat", "film camera", "basketball", "coral reef", "airliner", "airplane":
      break
    default: return nil
    }
    guard let entry = topics.first(where: { $0.3.contains(term) }) else { return nil }
    return PhotoBrief(subject: entry.0, search: term, preferred: entry.2, requiredTitle: term)
  }

  func acceptsTitle(_ title: String) -> Bool {
    guard !requiredTitle.isEmpty else { return true }
    let name = Self.normalized(title)
    return Self.has(name, requiredTitle) || Self.has(name, requiredTitle + "s")
      || (requiredTitle == "pit stop" && Self.has(name, "pitstop"))
  }

  static func forItem(_ item: Material, interests: [String], day: String) -> PhotoBrief? {
    if item.kind == .word {
      guard !Preferences.current.bool(forKey: hiddenKey(item)) else { return nil }
      return illustration(for: item, day: day)
    }
    return plan(topic: item.topic ?? "", context: item.title + " " + item.body,
      interests: item.topic?.key == "f1" ? interests : [], day: day, hint: item.photoSubject)
  }
  var bundled: PhotoCredit? {
    guard let source = Editions.credits.first(where: { $0.id == preferred }) else { return nil }
    guard let year else { return source }
    if source.date.hasPrefix("\(year)-") { return source }
    if archivePreview && source.date.hasPrefix("\(year-1)-") { return source }
    return nil
  }
}
