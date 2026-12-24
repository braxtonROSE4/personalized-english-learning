import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

// A private cache can only supply bytes for a line the app has independently
// located and selected. It is never a source of prompts, links or approvals.
struct InkCache: Codable, Sendable {
  struct Entry: Codable, Sendable {
    let word, fingerprint: String
    let line: SpokenLine
    let digest: String
    let bytes: Data
  }
  let version: Int
  let records: [Entry]
  static let limit = 24_000_000

  static func read(_ url: URL) throws -> (Data, InkCache) {
    let stream = try FileHandle(forReadingFrom: url)
    defer { try? stream.close() }
    guard let data = try stream.read(upToCount: limit + 1), data.count <= limit else { throw Tutor.invalid }
    let cache = try JSONDecoder().decode(Self.self, from: data)
    guard cache.version == 1, (1...300).contains(cache.records.count) else { throw Tutor.invalid }
    return (data, cache)
  }

  func validate() throws {
    var ids = Set<String>()
    for r in records {
      try Task.checkCancellation()
      guard r.fingerprint.count == 24, r.line.quote.count <= 500, r.word.count <= 35,
        r.line.url.count <= 500, r.line.picture.count <= 500,
        SpokenArchive.choices.contains(r.line.series),
        SpokenLine.words(r.line.quote).contains(r.word),
        ids.insert(r.fingerprint + r.line.id).inserted, r.bytes.count <= 3_000_000,
        r.bytes.starts(with: [0xff,0xd8,0xff]),
        SHA256.hash(data:r.bytes).map({String(format:"%02x",$0)}).joined() == r.digest,
        autoreleasepool(invoking: { Scenes.still(r.bytes, motion:false) != nil })
      else { throw Tutor.invalid }
    }
  }

  func frame(_ line: SpokenLine, for term: Material, sources: [String]) -> PhotoFrame? {
    guard sources.contains(line.series), WordArtPolicy.permits(line.id, for: term),
      let key = WordArtPolicy.fingerprint(term),
      let row = records.first(where: {
        $0.word == term.title.key && $0.fingerprint == key && $0.line == line
      }), row.bytes.count <= 3_000_000,
      SHA256.hash(data: row.bytes).map({String(format:"%02x",$0)}).joined() == row.digest,
      let image = Scenes.still(row.bytes,motion:false)
    else { return nil }
    return SpokenArchive.frame(line, image: image)
  }
}

extension WordPhotoPlanner {
  var inkFile: URL { file.appendingPathExtension("ink-cache") }
  func importInk(_ url: URL) throws -> Int {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let (data, cache) = try InkCache.read(url)
    try cache.validate()
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to:inkFile, options:[.atomic,.completeFileProtection])
    return cache.records.count
  }
  func removeInk() throws {
    if FileManager.default.fileExists(atPath: inkFile.path) {
      try FileManager.default.removeItem(at: inkFile)
    }
  }
  func inkCount() -> Int { (try? InkCache.read(inkFile).1.records.count) ?? 0 }
}

struct InkCachePicker: View {
  @EnvironmentObject var store: Store
  @State private var picking = false
  @State private var count = 0
  @State private var busy = false
  @State private var message = ""
  @State private var confirm = false
  var body: some View {
    VStack(alignment:.leading, spacing:8) {
      Button {
        picking = true
      } label: {
        Label(count == 0 ? tr("Import Ink cache", "导入 Ink 素材包") : tr("Replace Ink cache (\(count))","替换 Ink 素材包（\(count) 张）"), systemImage:"square.and.arrow.down")
          .frame(minHeight:44)
      }.buttonStyle(.borderless).accessibilityIdentifier("ink-import")
      Text(tr("Use only your own pack. When an enabled source matches, Ink sends the matching image to DeepSeek for review. Importing alone makes no requests.",
        "仅导入自己的素材包。已开启的来源命中同一句原文时，Ink 会把对应图片交给 DeepSeek 复核。导入时不会联网。"))
        .font(.footnote).foregroundStyle(.secondary)
      if count > 0 {
        Button(tr("Remove imported pack","移除导入的素材包"), role:.destructive) { confirm = true }
          .buttonStyle(.borderless).frame(minHeight:44)
      }
      if !message.isEmpty { Text(message).foregroundStyle(.secondary).font(.footnote) }
    }
    .disabled(busy)
    .task { count = await store.photoPlanner.inkCount() }
    .fileImporter(isPresented:$picking, allowedContentTypes:[.json]) { result in
      busy = true
      Task {
        defer { busy = false }
        do {
          count = try await store.photoPlanner.importInk(result.get())
          message = tr("Ready for the next preparation.","下次准备配图时生效。")
        } catch { message = tr("Could not import this pack. Check its format and size (24 MB max).","导入失败。请检查文件格式和大小（最多 24 MB）。") }
      }
    }
    .confirmationDialog(tr("Remove imported pack?", "移除导入的素材包？"),isPresented:$confirm) {
      Button(tr("Remove","移除"),role:.destructive) {
        Task {
          do {
            try await store.photoPlanner.removeInk()
            count = 0
            message = ""
          } catch { message = tr("Could not remove this pack.","移除失败。") }
        }
      }
    } message: {
      Text(tr("Already prepared lesson photos stay until cleared.", "已准备的课程配图会保留到清理缓存时。"))
    }
  }
}

// A personal export is a signed index plus JPEG slices. Only the candidates
// chosen for review are decoded. An optional prior review applies only to an exact lesson and interest profile.
struct InkShelf: Sendable {
  // Optional device cache, provisioned separately from the app and its backups.
  static let managed = URL.cachesDirectory.appendingPathComponent("InkScenes.inkpack")
  static var hasManagedCache: Bool {
    !ProcessInfo.processInfo.arguments.contains("-ui-testing")
      && FileManager.default.fileExists(atPath:managed.path)
  }
  static var auditUI: Bool {
    #if DEBUG
    let args = ProcessInfo.processInfo.arguments
    return args.contains("-ui-testing") && args.contains("-art-window")
    #else
    return false
    #endif
  }
  static let source = "Ink Library"
  static let revision = "InkShelfRevision"
  // Original illustrations are neither source quotations nor external links.
  static func isDiagram(_ row: Row) -> Bool {
    let line = row.line
    return row.illustration == true && line.series == "English Practice" &&
      line.url == "englishpractice://illustrations/" + row.fingerprint &&
      line.track == "diagram" && line.ms == 0 && line.picture.isEmpty &&
      line.quote.isEmpty && line.episode.isEmpty && (1...90).contains(line.title.count)
  }
  func card(for item: Material, sources: [String]) -> Row? {
    guard !sources.isEmpty, let fp = WordArtPolicy.fingerprint(item) else { return nil }
    return rows[fp]?.first { row in
      let line = row.line
      guard let cue = row.cardCue, (1...400).contains(cue.count),
        row.word == item.title.key, !line.isCover, (Self.isDiagram(row) || sources.contains(line.series)),
        WordArtPolicy.permits(line.id, for: item),
        PhotoSearch.suitableMetadata(cue), WordPhotos.safe(cue) else { return false }
      return row.illustration == true ||
        (line.complete && SpokenLine.useful(line.quote, word: row.word))
    }
  }
  static let publisher = "bzQ7UMHsrcb0P2yCscBgGKLKgAqPRCTsv1H2XardMFM="
  struct Review: Decodable, Sendable {
    let profile, cue: String
    let reviewedAt: Double
    func applies(_ profileID:String, now:Date=Date())->Bool {
      let age=now.timeIntervalSince1970-reviewedAt
      return age>=0 && age<7*86400 && profileID==profile && !cue.isEmpty && cue.count<=400
    }
  }
  static func profile(_ interests:[String], _ shows:[String])->String {
    let values = [interests,shows].map { Set($0.map(\.key)).sorted() }
    let bytes = (try? JSONEncoder().encode(values)) ?? Data()
    return SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
  }
  struct Row: Decodable, Sendable {
    let review: Review?
    // Only an explicitly published server card may contain these fields.
    let cardCue: String?
    let illustration: Bool?
    let word, fingerprint, family, original, digest: String
    let line: SpokenLine
    let start, size: Int
  }
  let data: Data
  let rows: [String:[Row]]
  let start: Int
  let version: String
  let count: Int
  static func open(_ url: URL) throws -> InkShelf {
    let values = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
    guard values.isRegularFile == true, let size=values.fileSize, (74...741000000).contains(size) else {throw Tutor.invalid}
    return try InkShelf(Data(contentsOf:url,options:.alwaysMapped))
  }
  init(_ data:Data, singleCard: Bool = false) throws {
    guard data.count > 72, data.count <= 741000000, data.prefix(4)==Data("INK2".utf8),
      let bytes=Data(base64Encoded:Self.publisher) else {throw Tutor.invalid}
    let key=try Curve25519.Signing.PublicKey(rawRepresentation:bytes)
    let digest=Data(SHA256.hash(data:data[68...]))
    guard key.isValidSignature(data[4..<68],for:digest) else {throw Tutor.invalid}
    let size=data[68..<72].reduce(0) { $0 * 256 + Int($1) }
    guard size<=55000000, size>0, size+72<data.count else {throw Tutor.invalid}
    let index=try JSONDecoder().decode([Row].self,from:data[72..<(72+size)])
    guard (1...95000).contains(index.count) else {throw Tutor.invalid}
    if singleCard && index.count != 1 { throw Tutor.invalid }
    let length=data.count-72-size
    var ids=Set<String>()
    for r in index {
      guard (1...3000000).contains(r.size),r.start>=0,r.start<=length-r.size,
        r.word.count<=35,r.fingerprint.count==24,r.original.count==64,r.family.count==16,
        ids.insert(r.fingerprint+r.line.id).inserted,
        Self.trusted(r.line) || (singleCard && Self.isDiagram(r)),
        singleCard == (r.cardCue != nil),
        r.illustration == true
          ? singleCard && (r.line.series == "Formula 1" || Self.isDiagram(r))
          : SpokenLine.words(r.line.quote).contains(r.word)
      else {throw Tutor.invalid}
    }
    self.data=data
    self.rows=Dictionary(grouping:index,by:{$0.fingerprint})
    self.start=72+size
    self.count=Set(index.map(\.original)).count
    self.version=digest.prefix(12).map{String(format:"%02x",$0)}.joined()
  }
  static func trusted(_ line:SpokenLine)->Bool {
    guard let url=URL(string:line.url),url.scheme=="https",url.user==nil,url.password==nil,
      url.port==nil,let host=url.host, line.quote.count<=153 else{return false}
    if line.isTVClip {
      let info=line.track.split(separator:":")
      let prefix=line.series=="Friends" ? "friends_" : ""
      guard ["The Big Bang Theory","Friends"].contains(line.series),
        info.count==3,info[1]==line.title,
        line.title.range(of:"^"+prefix+"s[0-9]{2}e[0-9]{2}_seg[0-9]+_clip_[0-9]+$",options:.regularExpression) != nil,
        line.title.hasPrefix(prefix+line.episode.lowercased()), !line.episode.isEmpty,
        let n=Int(info[2]),(1...300).contains(n),line.ms==Int((Double(n-1)*1000/3).rounded()),
        line.picture.isEmpty else {return false}
      return host=="huggingface.co" && url.path=="/datasets/allenai/Molmo2-TVQA/blob/26b689f73ee942349e06944bf746b6c77ae1724b/tvqa_preprocessed_subtitles.jsonl"
        && url.query==nil && url.fragment?.range(of:"^L[0-9]+$",options:.regularExpression) != nil
    }
    if line.track.hasPrefix("capture:") {
      let id=url.lastPathComponent
      let info=line.track.split(separator:":")
      guard line.isPlayerFrame,host=="youtu.be",line.picture.isEmpty,line.episode.isEmpty,
        id.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil,
        info.count==4,info[1].range(of:"^[a-f0-9]{64}$",options:.regularExpression) != nil,
        let first=Int(info[2]), let last=Int(info[3]),first>=0,first<=last,last-first<=15,
        (first...last).contains(line.ms/1000),line.ms>=0,line.ms%1000==0 else {return false}
      return line.url=="https://youtu.be/"+id+"?t="+String(line.ms/1000)
    }
    switch line.series {
    case "iShowSpeed":
      let id=url.lastPathComponent
      guard host=="youtu.be", id.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil,
        line.ms>=0, line.url=="https://youtu.be/"+id+"?t="+String(line.ms/1000) else {return false}
      if line.isPlayerFrame {
        guard line.picture.isEmpty,
              line.track.range(of:"^player:[a-f0-9]{40}:(after:)?[0-9]{1,7}$",options:.regularExpression) != nil,
              let n = Int(line.track.split(separator:":").last ?? "") else {return false}
        let delta = line.ms - n*10000
        return line.followsSpeech ? (10000...13000).contains(delta) : (0..<10000).contains(delta)
      }
      return line.track.hasPrefix("transcript:") && line.picture=="https://i.ytimg.com/vi/"+id+"/hqdefault.jpg"
    case "Friends": return host=="github.com" && url.path=="/declare-lab/MELD/blob/master/data/MELD/train_sent_emo.csv" && line.ms>=0
    case "Formula 1":return host=="www.formula1.com" && url.path.hasPrefix("/en/latest/article/") && URL(string:line.picture)?.host=="media.formula1.com"
    case "CS50","CS50 AI":return host=="youtu.be" && line.ms>=0 && URL(string:line.track)?.host=="cdn.cs50.net"
    case "Live tech":return host=="video.fosdem.org" && line.ms>=0 && URL(string:line.track)?.host==host
    case "Memes":
      return line.isMeme && ((host=="imgflip.com" && url.path.hasPrefix("/i/")) ||
        (host=="huggingface.co" && url.path.hasPrefix("/datasets/") && line.track.hasPrefix("archive:")))
    default:return host==SpokenArchive.shows[line.series] && line.url=="https://"+host+"/caption/"+line.episode+"/"+String(line.ms)
    }
  }
  func candidates(for term:Material,sources:[String])->[SpokenLine] {
    guard sources.contains(Self.source), let fp=WordArtPolicy.fingerprint(term) else{return []}
    return (rows[fp] ?? []).compactMap { row in
      let l=row.line
      // A thumbnail is a discovery lead on the Mac. It cannot illustrate a timed line.
      guard !l.isCover, row.word==term.title.key, sources.contains(l.series),l.complete,
        SpokenLine.useful(l.quote,word:row.word),WordArtPolicy.permits(l.id,for:term) else{return nil}
      return l
    }
  }
  func match(_ line:SpokenLine,_ item:Material)->Row? {
    guard let fp=WordArtPolicy.fingerprint(item) else{return nil}
    return rows[fp]?.first(where:{$0.line==line && $0.word==item.title.key})
  }
  func frame(_ line:SpokenLine,for term:Material,sources:[String])->PhotoFrame? {
    guard !line.isCover, sources.contains(Self.source), sources.contains(line.series),
      WordArtPolicy.permits(line.id,for:term),let r=match(line,term) else{return nil}
    let pos=start+r.start, bytes=data.subdata(in:pos..<(pos+r.size))
    guard SHA256.hash(data:bytes).map({String(format:"%02x",$0)}).joined()==r.digest,
      let image=Scenes.still(bytes,motion:false) else{return nil}
    if Self.isDiagram(r) {
      let credit = PhotoCredit(id:line.id, author:tr("English Practice · Diagram","English Practice · 示意图"),
        license:"", licenseURL:"", source:"", title:line.title, date:"", subject:"usage",
        filename:"", focusX:0.5, focusY:0.5)
      return PhotoFrame(image:UIImage(cgImage:image),credit:credit)
    }
    return SpokenArchive.frame(line,image:image)
  }
}

extension WordPhotoPlanner {
  var shelfFile: URL {file.appendingPathExtension("inkpack")}
  private var linkedShelf:URL { file.appendingPathExtension("ink-source") }
  private struct Link:Codable {
    var bookmark:Data
    var modified:Date?
    var size:Int?
    var version:String
  }
  var isLinked:Bool {FileManager.default.fileExists(atPath:linkedShelf.path)}
  func unlinkShelf() throws {
    if isLinked {try FileManager.default.removeItem(at:linkedShelf)}
  }
  // Only follow a file the learner explicitly linked. Never scan its directory.
  func refreshLinkedShelf() throws -> (Int,String)? {
    guard isLinked else {return nil}
    let old=try JSONDecoder().decode(Link.self,from:Data(contentsOf:linkedShelf))
    var stale=false
    let url=try URL(resolvingBookmarkData:old.bookmark,options:[.withoutUI],
                    relativeTo:nil,bookmarkDataIsStale:&stale)
    let scope=url.startAccessingSecurityScopedResource()
    defer {if scope {url.stopAccessingSecurityScopedResource()}}
    let attr=try url.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey])
    if !stale,attr.contentModificationDate != nil,old.modified==attr.contentModificationDate,
       old.size==attr.fileSize,FileManager.default.fileExists(atPath:shelfFile.path),
       Preferences.current.string(forKey:InkShelf.revision)==old.version {return nil}
    return try installShelf(url,link:true)
  }
  func installShelf(_ url:URL,link:Bool=false) throws -> (Int,String) {
    let scope=url.startAccessingSecurityScopedResource()
    defer {if scope {url.stopAccessingSecurityScopedResource()}}
    let attr=try url.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey])
    let shelf=try InkShelf.open(url)
    var record:Data?
    if link {
      let bookmark=try url.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
      record=try JSONEncoder().encode(Link(bookmark:bookmark,modified:attr.contentModificationDate,size:attr.fileSize,version:shelf.version))
    }
    try Task.checkCancellation()
    try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
    let previous=try? Data(contentsOf:linkedShelf)
    if let record {try record.write(to:linkedShelf,options:[.atomic,.completeFileProtection])}
    else {try unlinkShelf()}
    do {try shelf.data.write(to:shelfFile,options:[.atomic,.completeFileProtection])}
    catch {
      if let previous {try previous.write(to:linkedShelf,options:[.atomic,.completeFileProtection])}
      else {try unlinkShelf()}
      throw error
    }
    return (shelf.count,shelf.version)
  }
  func shelfCount()->Int { (try? InkShelf.open(shelfFile).count) ?? 0 }
}

struct ShelfPicker:View {
  @Binding var sources:[String]
  @EnvironmentObject var store:Store
  @State private var picking=false
  @State private var follow=false
  @State private var linked=false
  @State private var busy=false
  @State private var count=0
  @State private var importFailed=false
  @State private var remove=false
  var body:some View {
    VStack(alignment:.leading,spacing:6) {
      Button { follow=false;picking=true } label:{
        Label(count==0 ? tr("Import personal library","导入个人图库") : tr("Replace library · \(count) images","替换图库 · \(count) 张"),
          systemImage:"photo.on.rectangle.angled").frame(minHeight:44)
      }.buttonStyle(.borderless).accessibilityIdentifier("ink-shelf-import")
      if linked {
        Button(tr("Stop checking for updates","停止检查图库更新")){
          Task {
            do {try await store.photoPlanner.unlinkShelf();linked=false}
            catch {importFailed=true}
          }
        }.buttonStyle(.borderless).frame(minHeight:44).accessibilityIdentifier("ink-unlink")
      } else {
        Button(tr("Link a file for updates","关联可更新的图库文件")){follow=true;picking=true}
          .buttonStyle(.borderless).frame(minHeight:44).accessibilityIdentifier("ink-link")
      }
      Text(tr("Ink checks the linked file before preparing photos. If it’s unavailable or fails verification, Ink keeps your last copy.","备图前，Ink 会检查已关联的文件。文件不可用或验签失败时，继续使用上一次的图库。"))
        .font(.footnote).foregroundStyle(.secondary)
      if count>0 {
        Toggle(tr("Use library for original lines","从图库匹配原句"),isOn:Binding(get:{sources.contains(InkShelf.source)},set:{on in
          sources.removeAll{$0==InkShelf.source}
          if on {sources.append(InkShelf.source)}
          else {sources.removeAll {SpokenArchive.libraryChoices.contains($0)}}
        })).accessibilityIdentifier("ink-shelf-enabled")
        Text(tr("Choose sources below. Ink reuses matching reviews for 7 days and checks new matches with DeepSeek. Other lesson photos may still use web search.","在下方选择来源。Ink 会在七天内复用同一兴趣和词义下的审核结果，新候选会交给 DeepSeek 复核。其他课程图片仍可联网搜索。")).font(.footnote).foregroundStyle(.secondary)
        Button(tr("Remove library","移除图库"),role:.destructive){remove=true}.buttonStyle(.borderless).frame(minHeight:44)
      }
      if importFailed {Text(tr("Check the library signature and file size.","请检查图库签名和大小。")).font(.footnote)}
    }.disabled(busy).task{count=await store.photoPlanner.shelfCount();linked=await store.photoPlanner.isLinked}
    .fileImporter(isPresented:$picking,allowedContentTypes:[.data]) { result in
      busy=true
      Task {
        defer{busy=false}
        do {
          let installed=try await store.photoPlanner.installShelf(result.get(),link:follow)
          Preferences.current.set(installed.1,forKey:InkShelf.revision)
          count=installed.0;linked=follow;importFailed=false
          if SpokenArchive.enabled.contains(InkShelf.source){store.prepareWordPhotos(replace:true)}
        }catch{importFailed=true}
      }
    }
    .confirmationDialog(tr("Remove library?","移除图库？"),isPresented:$remove) {
      Button(tr("Remove","移除"),role:.destructive) {
        Task {
          do {
            try await store.photoPlanner.removeShelf()
            sources.removeAll{([InkShelf.source]+SpokenArchive.libraryChoices).contains($0)}
            Preferences.current.set(SpokenArchive.enabled.filter{!([InkShelf.source]+SpokenArchive.libraryChoices).contains($0)},forKey:SpokenArchive.key)
            store.stopWordPhotos()
            count=0;linked=false
          }catch{importFailed=true}
        }
      }
    }
  }
}
extension WordPhotoPlanner {
  func removeShelf() throws {
    try unlinkShelf()
    if FileManager.default.fileExists(atPath:shelfFile.path){try FileManager.default.removeItem(at:shelfFile)}
    Preferences.current.removeObject(forKey:InkShelf.revision)
  }
}

// One signed response per lesson. Never persist the data in URLCache, the
// three-day planner, or a study backup. Keep compressed bytes only between cards.
actor CardService {
  struct Picture: Sendable {
    let frame: PhotoFrame
    let cue: String
    let line: SpokenLine?
  }
  static let shared = CardService()
  static let enabled = "useCardServer"
  static let address = "wordPictureServer"
  static let credential = "WordPictureToken"
  static let byteLimit = 8_000_000
  static let responseLimit = 3_020_000

  struct Cache {
    private var entries: [String: (Data, Date)] = [:]
    private var order = [String]()
    private(set) var bytes = 0
    var count: Int { order.count }
    mutating func remove(_ key: String) {
      order.removeAll { $0 == key }
      bytes -= entries.removeValue(forKey: key)?.0.count ?? 0
    }
    mutating func get(_ key: String, now: Date) -> Data? {
      guard let (data, until) = entries[key] else { return nil }
      guard now < until else { remove(key); return nil }
      order.removeAll { $0 == key }
      order.append(key)
      return data
    }
    mutating func insert(_ data: Data, key: String, now: Date) {
      remove(key)
      guard data.count <= responseLimit else { return }
      while let first = order.first, count >= 32 || bytes + data.count > byteLimit {
        remove(first)
      }
      entries[key] = (data, now.addingTimeInterval(data.isEmpty ? 60 : 900))
      order.append(key)
      bytes += data.count
    }
  }

  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
  }
  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.httpMaximumConnectionsPerHost = 4
    config.timeoutIntervalForRequest = 5
    config.timeoutIntervalForResource = 8
    return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
  }()
  private let transport: (@Sendable (URL) async throws -> Data)?
  init(transport: (@Sendable (URL) async throws -> Data)? = nil) {
    self.transport = transport
  }

  private var cache = Cache()
  private var generation = 0

  static func endpoint(_ address: String) -> URL? {
    guard let url = URL(string: address), let host = url.host, !host.isEmpty,
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
    #if DEBUG && targetEnvironment(simulator)
      if host == "127.0.0.1" && url.scheme == "http" { return url }
    #endif
    return url.scheme == "https" ? url : nil
  }

  static let setupFile = URL.cachesDirectory.appendingPathComponent("CardAccess.dat")
  static let receipt = URL.cachesDirectory.appendingPathComponent("CardAccess.status")
  struct Access: Codable {
    let endpoint: String
    let token: String
    let nonce: String
  }

  static func allowedOrigin(_ value: String) -> Bool {
    value == "https://braxli-english-cards.pages.dev"
      || value.range(of: #"^https://[a-z0-9-]+[.][a-z0-9-]+[.]workers[.]dev\z"#,
                     options: .regularExpression) != nil
  }

  static func access(_ data: Data) throws -> Access {
    guard (65...1024).contains(data.count), let bytes = Data(base64Encoded: InkShelf.publisher),
      try Curve25519.Signing.PublicKey(rawRepresentation: bytes)
        .isValidSignature(data.prefix(64), for: data.dropFirst(64)) else { throw Tutor.invalid }
    let a = try JSONDecoder().decode(Access.self, from: data.dropFirst(64))
    guard allowedOrigin(a.endpoint),
      a.token.range(of: #"^[0-9a-f]{64}$"#, options:.regularExpression) != nil,
      UUID(uuidString:a.nonce) != nil else { throw Tutor.invalid }
    return a
  }

  // The signed provisioning file travels over the paired device connection.
  // Only the keychain retains the device secret after launch.
  static func provision() throws {
    guard FileManager.default.fileExists(atPath:setupFile.path),
      !ProcessInfo.processInfo.arguments.contains("-ui-testing") else { return }
    let a = try access(Data(contentsOf:setupFile))
    guard let host = endpoint(a.endpoint)?.host else { throw Tutor.invalid }
    try Vault.put(credential + "." + host, a.token)
    let prefs = Preferences.current
    prefs.set(a.endpoint, forKey:address)
    prefs.set(true, forKey:enabled)
    prefs.set(a.nonce, forKey:"cardCheck")
    try FileManager.default.removeItem(at:setupFile)
  }

  func verifyConnection(_ sample: Material) async {
    let prefs = Preferences.current
    guard let nonce = prefs.string(forKey:"cardCheck"), prefs.bool(forKey:Self.enabled),
      let server = prefs.string(forKey:Self.address) else { return }
    do {
      guard try await picture(for:sample, server:server, sources:SpokenArchive.allChoices) != nil,
        prefs.string(forKey:"cardCheck") == nonce else { throw Tutor.invalid }
      // Only retire the old managed cache after authenticated decoding succeeded.
      if InkShelf.hasManagedCache { try FileManager.default.removeItem(at:InkShelf.managed) }
      try Data((nonce + " ready").utf8).write(to:Self.receipt,options:.atomic)
      prefs.removeObject(forKey:"cardCheck")
    } catch {
      try? Data((nonce + " pending").utf8).write(to:Self.receipt,options:.atomic)
    }
  }

  private func fetch(_ url: URL) async throws -> Data {
    try Task.checkCancellation()
    if let transport { return try await transport(url) }
    guard let host = url.host else { throw Tutor.invalid }
    var token = Vault.get(Self.credential + "." + host)
    #if DEBUG && targetEnvironment(simulator)
      if url.host == "127.0.0.1", url.scheme == "http" {
        token = try String(contentsOf: URL.cachesDirectory.appendingPathComponent("test.token"),
          encoding: .utf8).clean
      }
    #endif
    guard !token.isEmpty else { throw Tutor.invalid }
    var request = URLRequest(url: url)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    let (stream, result) = try await session.bytes(for: request)
    guard let http = result as? HTTPURLResponse else { throw Tutor.invalid }
    if http.statusCode == 404 { return Data() }
    guard http.statusCode == 200, http.mimeType == "application/octet-stream",
      http.expectedContentLength <= Self.responseLimit else { throw Tutor.invalid }
    var data = Data()
    for try await byte in stream {
      guard data.count < Self.responseLimit else { throw Tutor.invalid }
      data.append(byte)
    }
    return data
  }

  static func decode(_ data: Data, for item: Material, sources: [String]) throws -> Picture {
    guard data.count <= responseLimit else { throw Tutor.invalid }
    let shelf = try InkShelf(data, singleCard: true)
    guard let row = shelf.card(for: item, sources: sources), let cue = row.cardCue,
      let frame = shelf.frame(row.line, for: item, sources: sources + [InkShelf.source, row.line.series])
    else { throw Tutor.invalid }
    return Picture(frame: frame, cue: cue, line: row.illustration == true ? nil : row.line)
  }

  // Access is conditional on a compressed-cache hit, including its original expiry.
  struct ReadyCache {
    private struct Entry {
      let key: String
      let picture: Picture
      let bytes: Int
    }
    static let byteLimit = 12_000_000
    private var entries = [Entry]()
    private(set) var bytes = 0
    var count: Int { entries.count }

    mutating func get(_ key: String) -> Picture? {
      guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
      let hit = entries.remove(at: index)
      entries.append(hit)
      return hit.picture
    }

    mutating func insert(_ picture: Picture, key: String) {
      guard let image = picture.frame.image.cgImage else { return }
      if let i = entries.firstIndex(where: { $0.key == key }) {
        bytes -= entries.remove(at: i).bytes
      }
      let cost = image.bytesPerRow * image.height
      guard cost <= Self.byteLimit else { return }
      while !entries.isEmpty && (count >= 4 || bytes + cost > Self.byteLimit) {
        bytes -= entries.removeFirst().bytes
      }
      entries.append(Entry(key: key, picture: picture, bytes: cost))
      bytes += cost
    }
  }

  private struct Flight {
    let id: UUID
    let task: Task<Picture?, Error>
    var waiters = Set<UUID>()
  }
  private var ready = ReadyCache()
  private var flights = [String: Flight]()
  private var window = Set<String>()
  private var owner: UUID?

  private func key(_ item: Material, server: String, sources: [String]) -> String? {
    guard !sources.isEmpty, let base = Self.endpoint(server),
      let fp = WordArtPolicy.fingerprint(item) else { return nil }
    let url = base.appendingPathComponent("cards").appendingPathComponent(fp)
    return url.absoluteString + "\u{1f}" + sources.joined(separator: "\u{1f}")
  }

  @discardableResult
  private func start(_ item: Material, server: String, sources: [String],
                     priority: TaskPriority) -> Flight? {
    guard let key = key(item, server: server, sources: sources),
      let base = Self.endpoint(server), let fp = WordArtPolicy.fingerprint(item) else { return nil }
    if let existing = flights[key] { return existing }
    let data = cache.get(key, now: Date())
    if let data, data.isEmpty || ready.get(key) != nil { return nil }
    let url = base.appendingPathComponent("cards").appendingPathComponent(fp)
    let id = UUID()
    let task = Task<Picture?, Error>(priority: priority) {
      defer {
        if flights[key]?.id == id { flights.removeValue(forKey: key) }
      }
      let response: Data
      if let data { response = data } else { response = try await fetch(url) }
      try Task.checkCancellation()
      guard flights[key]?.id == id else { throw CancellationError() }
      let picture = response.isEmpty ? nil : try Self.decode(response, for: item, sources: sources)
      if data == nil { cache.insert(response, key: key, now: Date()) }
      if let picture { ready.insert(picture, key: key) }
      return picture
    }
    let flight = Flight(id: id, task: task)
    flights[key] = flight
    return flight
  }

  func prefetch(_ items: [Material], server: String, sources: [String], owner: UUID) {
    guard !Task.isCancelled else { return }
    var plan: [(item: Material, key: String)] = []
    var wanted = Set<String>()
    for item in items.prefix(4) {
      guard let k = key(item, server: server, sources: sources),
        wanted.insert(k).inserted else { continue }
      plan.append((item, k))
    }
    self.owner = owner
    window = wanted
    for k in Array(flights.keys) { cancelIfUnused(k) }
    for (index, entry) in plan.enumerated() where flights[entry.key] == nil {
      start(entry.item, server: server, sources: sources,
            priority: index == 0 ? .userInitiated : .utility)
    }
  }

  func stopPrefetch(owner: UUID) {
    guard self.owner == owner else { return }
    self.owner = nil
    window.removeAll()
    for k in Array(flights.keys) { cancelIfUnused(k) }
    ready = ReadyCache()
  }

  private func cancelIfUnused(_ key: String) {
    guard !window.contains(key), flights[key]?.waiters.isEmpty == true else { return }
    flights.removeValue(forKey: key)?.task.cancel()
  }

  private func release(_ waiter: UUID, key: String) {
    flights[key]?.waiters.remove(waiter)
    cancelIfUnused(key)
  }

  func picture(for item: Material, server: String, sources: [String]) async throws -> Picture? {
    try Task.checkCancellation()
    guard let key = key(item, server: server, sources: sources) else { return nil }
    if let data = cache.get(key, now: Date()) {
      if data.isEmpty { return nil }
      if let hit = ready.get(key) { return hit }
    }
    guard let flight = start(item, server: server, sources: sources, priority: .userInitiated)
    else { return nil }
    let waiter = UUID()
    flights[key]?.waiters.insert(waiter)
    let ticket = generation
    let result = try await withTaskCancellationHandler {
      try await flight.task.value
    } onCancel: {
      Task { await self.release(waiter, key: key) }
    }
    try Task.checkCancellation()
    guard ticket == generation else { return nil }
    return result
  }

  func clear() {
    generation += 1
    for flight in flights.values { flight.task.cancel() }
    flights.removeAll()
    window.removeAll()
    owner = nil
    ready = ReadyCache()
    cache = Cache()
  }
}
