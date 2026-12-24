import CryptoKit
import SwiftUI

struct PhotoFrame: @unchecked Sendable {
  let image: UIImage
  let credit: PhotoCredit
}

actor PhotoAgent {
  static let shared: PhotoAgent = {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
        return PhotoAgent(
          directory: URL.cachesDirectory.appendingPathComponent(
            ProcessInfo.processInfo.arguments.contains("-art-lines") ? "LinePreview/Photos" :
            ProcessInfo.processInfo.arguments.contains("-art-channels") ? "ChannelPreview/Photos" :
            ProcessInfo.processInfo.arguments.contains("-art-clips") ? "ClipPreview/Photos" :
              (ProcessInfo.processInfo.arguments.contains("-art-window") ? "ArtPreview/Photos" : "TestEditorialPhotos")))
      }
    #endif
    return PhotoAgent()
  }()
  private let exclusions = "hiddenEditorialPhotos"
  private var hidden: Set<String> { Set(Preferences.current.stringArray(forKey: exclusions) ?? []) }
  func hide(_ id: String) {
    guard id.hasPrefix("commons-") else { return }
    stop()
    var blocked = hidden
    blocked.insert(id)
    Preferences.current.set(Array(blocked), forKey: exclusions)
    cache.removeAllObjects()
    next.removeAll()
    for url
      in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))
      ?? []
    {
      if let data = try? Data(contentsOf: url),
        let entry = try? JSONDecoder().decode(Stored.self, from: data), entry.credit.id == id
      {
        try? FileManager.default.removeItem(at: url)
      }
    }
  }
  static let automatic = "autoSearchLessonPhotos"
  static let refresh = "refreshLessonPhotos"
  static var allowed: Bool { Preferences.current.bool(forKey: automatic) }
  private struct Stored: Codable {
    let credit: PhotoCredit
    let bytes: Data
    let updated: Date
    var brief: PhotoBrief? = nil
    var verifiedFor: Set<String>? = nil
  }
  private var networkEnabled: Bool {
    #if DEBUG
    if ProcessInfo.processInfo.environment["RUN_PHOTO_SEARCH"] == "1" && dir.lastPathComponent == "WordPhotoAudit" { return true }
    #endif
    return Self.allowed
  }
  private let dir: URL
  private var requests = [PhotoBrief: Task<PhotoFrame?, Never>]()
  private var next = [PhotoBrief: Date]()
  private var generation = 0
  private var alternatives = [PhotoBrief:[PhotoCandidate]]()
  private let cache = NSCache<NSString, Pair>()
  private final class Pair: NSObject {
    let frame: PhotoFrame
    init(_ f: PhotoFrame) { frame = f }
  }
  init(directory: URL = URL.cachesDirectory.appendingPathComponent("EnglishPhotos-v2")) {
    dir = directory
    cache.totalCostLimit = 38 * 1024 * 1024
  }
  private func url(_ b: PhotoBrief) -> URL {
    let hash = SHA256.hash(data: Data(b.cacheKey.utf8)).map { String(format: "%02x", $0) }.joined()
    return dir.appendingPathComponent(hash + ".photo")
  }
  private func store(_ image: CGImage, credit: PhotoCredit, key: String) -> PhotoFrame {
    let f = PhotoFrame(image: UIImage(cgImage: image), credit: credit)
    cache.setObject(Pair(f), forKey: key as NSString, cost: image.bytesPerRow * image.height)
    return f
  }
  func saveScene(_ frame:PhotoFrame, as b:PhotoBrief) throws {
    try Task.checkCancellation()
    guard networkEnabled, b.subject == "scene", frame.credit.isScene,
      let bytes = frame.image.jpegData(compressionQuality:0.91), let cg = frame.image.cgImage
    else {throw Tutor.invalid}
    let entry = Stored(credit:frame.credit,bytes:bytes,updated:Date(),brief:b)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    try JSONEncoder().encode(entry).write(to:url(b),options:[.atomic,.completeFileProtection])
    prune()
    _ = store(cg,credit:frame.credit,key:b.cacheKey)
  }
  func local(_ b: PhotoBrief, remote: Bool) -> PhotoFrame? {
    let key = b.cacheKey
    if remote && !b.localOnly {
      if b.subject != "scene", b.subject != "word", let f = cache.object(forKey: key as NSString) { return f.frame }
      if let data = try? Data(contentsOf: url(b)),
        let record = try? JSONDecoder().decode(Stored.self, from: data),
        !hidden.contains(record.credit.id), Date().timeIntervalSince(record.updated) < (b.subject == "scene" ? 7 : 30) * 86400,
        let image = b.subject == "scene" ? Scenes.still(record.bytes,motion:false) : PhotoAnalysis.decode(record.bytes)
      {
        if Date().timeIntervalSince(record.updated) < 86400 {
          next[b] = record.updated.addingTimeInterval(86400)
        }
        return store(image, credit: record.credit, key: key)
      }
    }
    guard let seed = b.bundled else { return nil }
    if let item = cache.object(forKey: seed.id as NSString) { return item.frame }
    let path = Editions.root.appendingPathComponent("Photos/" + seed.filename)
    guard let bytes = try? Data(contentsOf: path), let image = PhotoAnalysis.decode(bytes) else {
      return nil
    }
    return store(image, credit: seed, key: seed.id)
  }
  private func prune() {
    let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
    guard
      let files = try? FileManager.default.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: Array(keys))
    else { return }
    let dated = files.compactMap { f -> (URL, Date, Int)? in
      guard let v = try? f.resourceValues(forKeys: keys) else { return nil }
      return (f, v.contentModificationDate ?? .distantPast, v.fileSize ?? 0)
    }.sorted { $0.1 > $1.1 }
    var bytes = 0
    for (url, date, size) in dated {
      bytes += size
      if bytes > 60_000_000 || Date().timeIntervalSince(date) > 30 * 86400 {
        try? FileManager.default.removeItem(at: url)
      }
    }
  }
  func clear() {
    generation += 1
    for task in requests.values { task.cancel() }
    requests.removeAll()
    alternatives.removeAll()
    next.removeAll()
    cache.removeAllObjects()
    try? FileManager.default.removeItem(at: dir)
  }
  func stop() {
    generation += 1
    for task in requests.values { task.cancel() }
    requests.removeAll()
    alternatives.removeAll()
  }
  func refresh(_ b: PhotoBrief) async -> PhotoFrame? {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-ui-testing")
        && ProcessInfo.processInfo.arguments.contains("-offline-photos")
      {
        return nil
      }
    #endif
    guard networkEnabled, !b.localOnly, !Task.isCancelled else { return nil }
    if let active = requests[b] { return await active.value }
    if let date = next[b], date > Date() { return local(b, remote: true) }
    let epoch = generation
    let task = Task(priority: .utility) { await self.search(b, epoch: epoch) }
    requests[b] = task
    let value = await task.value
    if epoch == generation {
      requests[b] = nil
      next[b] = Date().addingTimeInterval(value == nil ? 1800 : 86400)
    }
    return value
  }
  private func search(_ b: PhotoBrief, epoch: Int) async -> PhotoFrame? {
    do {
      let result = try await PhotoSearch.fetch(PhotoSearch.endpoint(b), image: false)
      let candidates = try PhotoSearch.parse(result, for: b)
      #if DEBUG
        if dir.lastPathComponent == "WordPhotoAudit" { print("PHOTO_FOUND",b.search,candidates.count) }
      #endif
      let prior = local(b, remote: true)?.credit
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-trace-photo") {
          NSLog("Photo check found %d candidates", candidates.count)
        }
      #endif
      let eligible = candidates.filter { candidate in
        let credit = candidate.credit
        if credit.id == prior?.id || hidden.contains(credit.id) { return false }
        if b.year != nil, let prior, credit.date <= prior.date { return false }
        return b.bundled == nil || b.year != nil || candidate.score >= 22
      }
      if b.subject == "word" {
        if alternatives.count >= 40 { alternatives.removeAll() }
        alternatives[b] = Array(eligible.prefix(5))
      }
      for c in eligible.prefix(4) {
        guard !Task.isCancelled, epoch == generation, networkEnabled else { return nil }
        guard let bytes = try? await PhotoSearch.download(c), !Task.isCancelled,
          epoch == generation, networkEnabled,
          let image = PhotoAnalysis.decode(bytes),
          let info = PhotoAnalysis.inspect(image, credit: c.credit)
        else { continue }
        guard !Task.isCancelled, networkEnabled else { return nil }
        if b.subject == "word" {
          let remaining = Array(eligible.drop(while: { $0.credit.id != c.credit.id }).dropFirst())
          alternatives[b] = Array(Self.diverse(remaining,after:info).prefix(4))
        }
        let record = Stored(credit: info, bytes: bytes, updated: Date(), brief:b)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(
          to: url(b), options: [.atomic, .completeFileProtection])
        prune()
        return store(image, credit: info, key: b.cacheKey)
      }
    } catch {
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-trace-photo") {
          NSLog("Photo request failed %d", (error as NSError).code)
        }
      #endif
    }
    return nil
  }
  // Prefer a genuinely different view when a burst of similar photographs
  // dominates the search results. Keep the original ranking inside each group.
  static func diverse(_ candidates:[PhotoCandidate], after first:PhotoCredit) -> [PhotoCandidate] {
    func subject(_ title:String) -> String {
      PhotoBrief.normalized(title).split(separator:" ").filter { !$0.contains(where: \.isNumber) }
        .prefix(6).joined(separator:" ")
    }
    var authors = Set([first.author.key])
    var names = Set([subject(first.title)])
    var different = [PhotoCandidate](), related = [PhotoCandidate](), similar = [PhotoCandidate]()
    for candidate in candidates {
      let credit = candidate.credit
      guard names.insert(subject(credit.title)).inserted else { similar.append(candidate); continue }
      if authors.insert(credit.author.key).inserted { different.append(candidate) }
      else { related.append(candidate) }
    }
    return different + related + similar
  }

  // Reuse candidate metadata already returned by Commons. No extra search.
  func alternate(_ brief:PhotoBrief) async -> (PhotoBrief,PhotoFrame)? {
    guard brief.subject == "word", let options = alternatives.removeValue(forKey:brief) else { return nil }
    let epoch = generation
    for c in options {
      guard !Task.isCancelled,epoch == generation,networkEnabled else { return nil }
      guard !hidden.contains(c.credit.id), let bytes = try? await PhotoSearch.download(c),
        !Task.isCancelled,epoch == generation,networkEnabled,
        let image = PhotoAnalysis.decode(bytes),
        let credit = PhotoAnalysis.inspect(image,credit:c.credit) else { continue }
      var b = brief
      b.cue = credit.id
      let stored = Stored(credit:credit,bytes:bytes,updated:Date(),brief:b)
      do {
        try JSONEncoder().encode(stored).write(to:url(b),options:[.atomic,.completeFileProtection])
        if let n = options.firstIndex(where:{ $0.credit.id == c.credit.id }), n + 1 < options.count {
          alternatives[b] = Array(options.dropFirst(n + 1))
        }
        prune()
        return (b,store(image,credit:credit,key:b.cacheKey))
      } catch { return nil }
    }
    return nil
  }
  // Store endorsements with the bytes. Hiding, clearing or evicting the file
  // also removes its endorsements. Never retain private examples or profile text.
  func approve(_ brief: PhotoBrief, id: String, item: Material) throws {
    try Task.checkCancellation()
    guard brief.subject == "word", networkEnabled, !hidden.contains(id),
      let tag = WordArtPolicy.fingerprint(item) else { return }
    let dest = url(brief)
    guard let data = try? Data(contentsOf: dest),
      var entry = try? JSONDecoder().decode(Stored.self, from: data),
      entry.credit.id == id else { return }
    var verified = entry.verifiedFor ?? []
    guard verified.insert(tag).inserted else { return }
    entry.verifiedFor = verified
    try JSONEncoder().encode(entry).write(to: dest, options: [.atomic, .completeFileProtection])
  }

  func wordGallery() -> [String:(title:String,brief:PhotoBrief)] {
    var entries = [String:(title:String,brief:PhotoBrief)]()
    for c in Editions.credits {
      entries[c.id] = (c.title,PhotoBrief(subject:c.subject,search:"",preferred:c.id,localOnly:true))
    }
    return entries
  }

  func approvedGallery(_ subjects: Set<String>) -> [String:(title:String,brief:PhotoBrief,tags:Set<String>)] {
    let tags = subjects
    var entries = [String:(title:String,brief:PhotoBrief,tags:Set<String>)]()
    let files = (try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)) ?? []
    for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "photo" {
      if Task.isCancelled { break }
      if let data = try? Data(contentsOf:file), let saved = try? JSONDecoder().decode(Stored.self,from:data),
        let approved = saved.verifiedFor, !approved.isDisjoint(with: tags),
        let brief = saved.brief, !saved.credit.isScene, Date().timeIntervalSince(saved.updated) < 30 * 86400,
        !hidden.contains(saved.credit.id), PhotoSearch.suitableMetadata(saved.credit.title),
        WordPhotos.safe(saved.credit.title) {
        entries[saved.credit.id] = (saved.credit.title,brief,approved)
      }
    }
    return entries
  }
  func credits() -> [PhotoCredit] {
    let files =
      (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    return files.compactMap { f in
      guard let data = try? Data(contentsOf: f) else { return nil }
      guard let record = try? JSONDecoder().decode(Stored.self, from:data),
        record.credit.subject != "word" || record.verifiedFor?.isEmpty == false,
        !hidden.contains(record.credit.id) else { return nil }
      return record.credit
    }
  }
}

// Called only after an accepted plan or successful lesson commit. The archive and
// photo cache have independent lifetimes. Cancelling a photo cannot discard a lesson.
extension Store {
  func prepareLessonPhotos(_ newItems: [Material] = []) {
    guard ready, PhotoAgent.allowed else { return }
    var briefs = newItems.prefix(6).compactMap {
      PhotoBrief.forItem($0, interests: interests, day: today)
    }
    if let session = course?.current, let c = course,
      let b = PhotoBrief.plan(
        topic: session.recipe?.topic ?? c.plan.interest, context: session.photoContext,
        interests: interests, day: today, hint: session.packet?.photoSubject)
    {
      briefs.append(b)
    }
    if !WordPhotos.enabled, let head = schedule.cards.first?.item,
      let b = PhotoBrief.forItem(head, interests: interests, day: today)
    {
      briefs.append(b)
    }
    Task(priority: .utility) {
      for b in Set(briefs) where PhotoAgent.allowed {
        _ = await PhotoAgent.shared.local(b, remote: true)
        _ = await PhotoAgent.shared.refresh(b)
      }
    }
  }
}

struct PhotoPreferences: View {
  @AppStorage(PhotoAgent.automatic, store: Preferences.current) private var enabled = false
  @AppStorage(PhotoAgent.refresh, store: Preferences.current) private var version = 0
  @EnvironmentObject var s: Store
  @AppStorage(WordPhotos.setting, store: Preferences.current) private var prepare = false
  @AppStorage(CardService.enabled, store: Preferences.current) private var useServer = false
  @AppStorage(CardService.address, store: Preferences.current) private var cardServer = ""
  @State private var clearing = false
  @State private var terms = ""
  @State private var channels = Scenes.channelsEnabled
  @State private var shows = ""
  @State private var sources = SpokenArchive.enabled
  @AppStorage(PhotoBrief.publicTopics, store: Preferences.current) private var approved = ""
  var body: some View {
    Section {
      if !cardServer.isEmpty {
        Toggle(tr("Word pictures", "单词配图"), isOn: $useServer)
          .accessibilityIdentifier("cloud-word-pictures")
          .onChange(of: useServer) { _, on in
            version += 1
            if !on { Task { await CardService.shared.clear() } }
          }
        Text(tr("Loads one picture and its source using a lesson identifier. No study history or example text is sent.",
          "打开词卡时，应用只发送词义编号，按需读取图片和出处。学习记录和例句原文不会上传。"))
          .font(.footnote).foregroundStyle(.secondary)
      }
      Toggle(tr("Find lesson photos automatically", "自动查找课程照片"), isOn: $enabled)
        .accessibilityIdentifier("auto-photos")
        .onChange(of: enabled) { _, on in
          if on { s.prepareLessonPhotos() } else {
            prepare = false
            Preferences.current.removeObject(forKey:Scenes.preference); Preferences.current.removeObject(forKey:Scenes.channelOptIn); channels = false; sources = []; Preferences.current.removeObject(forKey:SpokenArchive.key)
            shows = ""
            s.stopWordPhotos()
            Task { await PhotoAgent.shared.stop() }
          }
        }
      if enabled {
        Toggle(tr("Prepare word photos with Ink", "让 Ink 提前三天准备词图"), isOn: $prepare)
          .accessibilityIdentifier("ink-word-photos")
          .onChange(of: prepare) { _, on in
            if on { sources = SpokenArchive.enabled; s.prepareWordPhotos(replace:true) } else { Preferences.current.removeObject(forKey:Scenes.preference); Preferences.current.removeObject(forKey:Scenes.channelOptIn); channels = false; sources = []; Preferences.current.removeObject(forKey:SpokenArchive.key); shows = ""; s.stopWordPhotos() }
          }
        Text(tr("Photos and official product screenshots for today and the next two days. DeepSeek uses your words, definitions, examples, interests and photo previews. This uses your API credits. Reviews hide photos until you ask.",
          "为今天和后两天准备照片和官方产品截图。DeepSeek 会收到单词、释义、例句、兴趣和候选缩略图，消耗你的 API 额度。复习时点提示才显示图片。"))
          .font(.footnote).foregroundStyle(.secondary)
        if prepare {
          FavoriteSources(value:$shows,channels:$channels,suggestions:s.data.plan.interest).onAppear {shows = Scenes.favorites.joined(separator:", ")}
          SpokenPicker(sources:$sources)
          if sources != SpokenArchive.enabled || Scenes.topics(shows) != Scenes.favorites || channels != Scenes.channelsEnabled {
            Button(tr("Update sources","更新素材来源")) {
              Preferences.current.set(InkShelf.hasManagedCache ? sources.filter{$0 != InkShelf.source} : sources,forKey:SpokenArchive.key)
              sources = SpokenArchive.enabled
              Preferences.current.set(channels,forKey:Scenes.channelOptIn)
              Preferences.current.set(Scenes.topics(shows).joined(separator:", "),forKey:Scenes.preference)
              s.prepareWordPhotos(replace:true)
            }
          }
        }
        if prepare && !s.photoStatus.isEmpty {
          Text(s.photoStatus).font(.footnote).foregroundStyle(Color.sea).accessibilityIdentifier("word-photo-status")
        }
        DisclosureGroup(tr("Add public photo keywords", "添加公开搜图关键词")) {
          Text(
            tr(
              "Up to 12 subjects, separated by commas. Use letters and spaces only. These terms may be sent to Wikimedia when a lesson matches.",
              "最多 12 个主题，用逗号分隔，仅使用文字和空格。课程匹配时会将这些词发送至 Wikimedia。")
          ).font(.footnote)
          TextField(tr("For example, jazz guitar", "比如，爵士吉他"), text: $terms, axis: .vertical)
            .onAppear { terms = approved }.accessibilityIdentifier("public-photo-topics")
          let values = PhotoBrief.approved(terms)
          let valid =
            terms.clean.isEmpty
            || values.count
              == terms.components(separatedBy: CharacterSet(charactersIn: ",，、")).count
          if !valid {
            Text(tr("Check the number of topics and spelling.", "请检查主题数量和格式。")).foregroundStyle(
              .red
            ).font(.footnote)
          }
          Button(tr("Apply photo keywords now", "立即应用搜图关键词")) {
            approved = values.joined(separator: ", ")
            version += 1
            s.prepareLessonPhotos()
          }.disabled(!valid || terms == approved)
        }
      }
      NavigationLink {
        PhotoCredits()
      } label: {
        Label(tr("Photo sources", "照片来源"), systemImage: "photo.on.rectangle")
      }
      Button(tr("Clear downloaded photos", "清除已下载的照片")) { clearing = true }
        .confirmationDialog(tr("Remove cached photos?", "要清除照片缓存吗？"), isPresented: $clearing) {
          Button(tr("Clear and turn off search", "清除并关闭搜图"), role: .destructive) {
            enabled = false
            prepare = false
            Preferences.current.removeObject(forKey:Scenes.preference); Preferences.current.removeObject(forKey:Scenes.channelOptIn); channels = false; sources = []; Preferences.current.removeObject(forKey:SpokenArchive.key)
            shows = ""
            s.stopWordPhotos()
            useServer = false
            Task { await CardService.shared.clear() }
            Task { await s.photoPlanner.clear() }
            Preferences.current.removeObject(forKey:Scenes.preference); Preferences.current.removeObject(forKey:Scenes.channelOptIn); channels = false; sources = []; Preferences.current.removeObject(forKey:SpokenArchive.key)
            approved = ""
            terms = ""
            Task {
              await PhotoAgent.shared.clear()
              version += 1
            }
          }
        }
    } header: {
      Text(tr("Lesson photography", "课程摄影"))
    } footer: {
      Text(
        tr(
          "This switch takes effect immediately. Photo search uses public keywords on Wikimedia Commons. Optional clips use Exa. Your answers, notes and lesson text stay out of the search. Offline photos remain available.",
          "此开关立即生效。照片使用 Wikimedia Commons 公开关键词，选填剧集后使用 Exa，不发送答案、笔记或课程原文。关闭后使用内置照片。"))
    }
  }
}

struct PhotoCredits: View {
  @State private var remote: [PhotoCredit] = []
  @AppStorage(PhotoAgent.refresh, store: Preferences.current) private var version = 0
  var entries: [PhotoCredit] {
    var seen = Set<String>()
    return (remote + Editions.credits).filter { seen.insert($0.id).inserted }
  }
  var body: some View {
    List {
      Text(
        tr(
          "Photos are illustrative. The date and event below refer to the photograph. Photos are resized, cropped and selectively blurred. Each adaptation retains the original photo license.",
          "照片用于说明主题。下方标明照片本身的日期和场合。照片经缩放、裁切及局部柔焦，处理后的照片沿用各自原许可。")
      ).font(.footnote)
      ForEach(entries) { item in
        VStack(alignment: .leading, spacing: 6) {
          if !item.id.hasPrefix("commons-"),
            let image = UIImage(
              contentsOfFile: Editions.root.appendingPathComponent("Photos/" + item.filename).path)
          {
            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 170).clipShape(
              RoundedRectangle(cornerRadius: 12))
          }
          Text(item.title).font(.headline)
          Text([item.author, item.date].filter { !$0.isEmpty }.joined(separator: " · ")).font(
            .subheadline)
          HStack {
            if let url = URL(string: item.source) { Link(tr("Original", "原作"), destination: url) }
            if !item.licenseURL.isEmpty, let url = URL(string: item.licenseURL) { Link(item.license, destination: url) }
          }.buttonStyle(.borderless).font(.footnote)
          if item.id.hasPrefix("commons-") {
            Button(tr("Don’t show this photo again", "不再显示这张照片")) {
              Task {
                await PhotoAgent.shared.hide(item.id)
                remote = await PhotoAgent.shared.credits()
                version += 1
              }
            }.buttonStyle(.borderless).font(.footnote).accessibilityIdentifier("block-" + item.id)
          }
        }
      }
    }.navigationTitle(tr("Photo sources", "照片来源")).task {
      remote = await PhotoAgent.shared.credits()
    }
  }
}
