import Compression
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

// The storage provider owns authentication. The study archive never includes
// provider credentials, local bookmarks, image caches or conversation history.
// A future Google Sign-In adapter handles OAuth and owns its keychain session.
// Only the stable account identifier may be persisted in the link.
protocol GoogleProgressSignIn: Sendable {
  @MainActor func signIn() async throws -> String
  func provider(accountID: String) throws -> any ProgressProvider
}

protocol ProgressProvider {
  func versions() throws -> [StudyVersion]
  func read(_ version: StudyVersion) throws -> Archive
  func append(_ archive: Archive, replacing heads: Set<UUID>) throws -> StudyVersion
}

struct StudyVersion: Identifiable, Equatable {
  let id: UUID
  let parents: Set<UUID>
  let date: Date
  let url: URL
  let uploaded: Bool
  static func successor(of original: UUID, in versions: [Self]) -> Self? {
    let latest = heads(versions)
    guard latest.count == 1, let result = versions.first(where: { latest.contains($0.id) }),
      result.id != original, Set(versions.map(\.id)).count == versions.count
    else { return nil }
    let byID = Dictionary(uniqueKeysWithValues: versions.map { ($0.id, $0) })
    var cursor = result
    var visited = Set<UUID>()
    while cursor.parents.count == 1, let parent = cursor.parents.first,
      visited.insert(cursor.id).inserted
    {
      if parent == original { return result }
      guard let next = byID[parent] else { return nil }
      cursor = next
    }
    return nil
  }
  static func heads(_ versions: [Self]) -> Set<UUID> {
    Set(versions.map(\.id)).subtracting(versions.flatMap(\.parents))
  }
}

struct DriveFolder: ProgressProvider {
  let folder: URL
  let requireCloud: Bool
  init(_ folder: URL, requireCloud: Bool = true) throws {
    let info = try folder.resourceValues(forKeys: [
      .isDirectoryKey, .isUbiquitousItemKey, .isSymbolicLinkKey,
    ])
    guard info.isDirectory == true, info.isSymbolicLink != true,
      !requireCloud || info.isUbiquitousItem == true
    else {
      throw Problem(tr("Choose a private folder in iCloud Drive.", "请选择 iCloud 云盘中的私人文件夹。"))
    }
    self.folder = folder
    self.requireCloud = requireCloud
  }

  static let invalid = Problem(
    tr("This copy couldn’t be verified. Your current progress is safe.", "副本校验失败，当前进度已保留。"))
  static func checksum(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  static func payload(_ archive: Archive) throws -> Data {
    var copy = archive
    copy.plan = archive.plan.sharedPlan
    copy.studyEvents = nil
    copy.messages = []
    copy.askHistory = nil
    copy.pending = nil
    copy.undo = nil
    copy.lastApplied = nil
    copy.live = nil
    copy.pastChats = nil
    let bytes = try JSONEncoder().encode(copy)
    guard bytes.count <= 64_000_000 else { throw invalid }
    let packed = try (bytes as NSData).compressed(using: .lzfse) as Data
    guard packed.count < bytes.count else {
      return Data("EP01".utf8) + Data(SHA256.hash(data: bytes)) + bytes
    }
    var size = UInt32(bytes.count).bigEndian
    let payload = withUnsafeBytes(of: &size) { Data($0) } + packed
    return Data("EP02".utf8) + Data(SHA256.hash(data: payload)) + payload
  }
  static func decode(_ data: Data) throws -> Archive {
    guard data.count > 36, data.count <= 64_000_040,
      data[4..<36].elementsEqual(SHA256.hash(data: data.dropFirst(36)))
    else { throw invalid }
    var bytes = Data(data.dropFirst(36))
    if data.prefix(4) == Data("EP02".utf8) {
      let size = bytes.prefix(4).reduce(0) { $0 * 256 + Int($1) }
      guard bytes.count > 4, (1...64_000_000).contains(size) else { throw invalid }
      var original = Data(count: size + 1)
      let written = original.withUnsafeMutableBytes { dst in
        bytes.withUnsafeBytes { src in
          compression_decode_buffer(
            dst.bindMemory(to: UInt8.self).baseAddress!, size + 1,
            src.bindMemory(to: UInt8.self).baseAddress! + 4, bytes.count - 4, nil, COMPRESSION_LZFSE
          )
        }
      }
      guard written == size else { throw invalid }
      bytes = original.prefix(size)
    } else if data.prefix(4) != Data("EP01".utf8) {
      throw invalid
    }
    let a = try JSONDecoder().decode(Archive.self, from: bytes)
    guard a.plan.valid, a.revision >= 0, a.revision < Int.max - 1,
      a.messages.isEmpty, a.askHistory == nil, a.live == nil, a.pastChats == nil, a.pending == nil, a.undo == nil,
      Set(a.attempts.map(\.id)).count == a.attempts.count,
      Set(a.materials.map(\.id)).count == a.materials.count,
      a.attempts.allSatisfy({ (1...3).contains($0.rating) && Day.date($0.day) != nil }),
      a.memory.allSatisfy({ key, m in
        key == Memory.key(m.item, m.mode) && Day.date(m.due) != nil && (1...3).contains(m.rating)
          && (0.001...1e9).contains(m.state.s) && (1...10).contains(m.state.d)
      })
    else { throw invalid }
    return a
  }
  func versions() throws -> [StudyVersion] {
    let urls = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
    return try urls.compactMap { url in
      let parts = url.deletingPathExtension().lastPathComponent.split(separator: "_")
      guard url.pathExtension == "epstudy", parts.first == "Practice" else { return nil }
      guard parts.count >= 2, let id = UUID(uuidString: String(parts[1])) else {
        throw Self.invalid
      }
      let parents = parts.dropFirst(2).compactMap { UUID(uuidString: String($0)) }
      guard parents.count == parts.count - 2 else { throw Self.invalid }
      let info = try url.resourceValues(forKeys: [
        .contentModificationDateKey, .ubiquitousItemIsUploadedKey, .isSymbolicLinkKey,
      ])
      guard info.isSymbolicLink != true else { throw Self.invalid }
      return StudyVersion(
        id: id, parents: Set(parents), date: info.contentModificationDate ?? .distantPast,
        url: url, uploaded: info.ubiquitousItemIsUploaded == true)
    }.sorted { $0.date > $1.date }
  }
  func read(_ version: StudyVersion) throws -> Archive {
    let url = version.url
    guard
      url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
    else { throw Self.invalid }
    let info = try url.resourceValues(forKeys: [
      .isSymbolicLinkKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey,
    ])
    guard info.isSymbolicLink != true, (info.fileSize ?? 0) <= 64_000_040 else {
      throw Self.invalid
    }
    if requireCloud && info.ubiquitousItemDownloadingStatus == .notDownloaded {
      try FileManager.default.startDownloadingUbiquitousItem(at: url)
      throw Problem(tr("Downloading from iCloud. Try again shortly.", "正在从 iCloud 下载，请稍后重试。"))
    }
    var error: NSError?
    var result: Result<Archive, Error>?
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { path in
      result = Result { try Self.decode(Data(contentsOf: path, options: .mappedIfSafe)) }
    }
    if let error { throw error }
    guard let result else { throw Self.invalid }
    return try result.get()
  }
  func append(_ archive: Archive, replacing heads: Set<UUID>) throws -> StudyVersion {
    let versions = try versions()
    guard heads == StudyVersion.heads(versions), heads.count <= 4 else {
      throw Problem(
        tr(
          "Another device has a different copy. Review the saved versions.", "另一台设备有不同的进度，请检查已有副本。")
      )
    }
    let id = UUID()
    let filename =
      (["Practice", id.uuidString] + heads.map(\.uuidString).sorted()).joined(separator: "_")
      + ".epstudy"
    let url = folder.appendingPathComponent(filename)
    let bytes = try Self.payload(archive)
    var error: NSError?
    var failure: Error?
    NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &error) { path in
      do {
        try bytes.write(
          to: path, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      } catch { failure = error }
    }
    if let error { throw error }
    if let failure { throw failure }
    guard let saved = try self.versions().first(where: { $0.id == id }) else { throw Self.invalid }
    return saved
  }
}

// A new device always offers a preview first. Immutable versions preserve both
// branches if two offline devices happen to change the same starting version.
@MainActor final class StudySync: ObservableObject {
  struct Link: Codable {
    var bookmark: Data
    var googleAccountID: String? = nil
    var head: UUID?
    var local: String?
  }
  struct Preview: Identifiable {
    let id = UUID()
    let data: Archive
    let revision: Int
    let version: StudyVersion
    let heads: Set<UUID>
  }
  @Published var message = ""
  @Published var recovery = [StudyVersion]()
  var recoveryFolder: URL {
    file.deletingLastPathComponent().appendingPathComponent(
      file.lastPathComponent + ".recovery", isDirectory: true)
  }
  func refreshRecovery() {
    recovery = (try? DriveFolder(recoveryFolder, requireCloud: false).versions()) ?? []
  }
  func preserve(_ archive: Archive) throws {
    try FileManager.default.createDirectory(at: recoveryFolder, withIntermediateDirectories: true)
    let provider = try DriveFolder(recoveryFolder, requireCloud: false)
    _ = try provider.append(archive, replacing: StudyVersion.heads(try provider.versions()))
    refreshRecovery()
  }
  // Only apply a linear successor on startup if this exact local file was
  // synchronized. First-time restore and diverging histories require a choice.
  func resume(_ store: Store) async {
    guard let link, let head = link.head, let hash = link.local, !busy,
      store.data.pending == nil, store.data.undo == nil
    else {
      schedule(now: true)
      return
    }
    busy = true
    let revision = store.data.revision
    let file = file
    defer {
      busy = false
      pending = false
      schedule(now: true)
    }
    do {
      let next = try await Task.detached(priority: .utility) { () -> (UUID, Archive)? in
        guard try DriveFolder.checksum(Data(contentsOf: file)) == hash else { return nil }
        return try self.access(link) { drive in
          guard let version = StudyVersion.successor(of: head, in: try drive.versions()) else {
            return nil
          }
          return (version.id, try drive.read(version))
        }
      }.value
      guard let (id, value) = next, store.data.revision == revision,
        try DriveFolder.checksum(Data(contentsOf: file)) == hash,
        Set(store.data.attempts.map(\.id)).isSubset(of: Set(value.attempts.map(\.id))),
        store.restoreStudy(value, revision: revision)
      else { return }
      try update(
        Link(bookmark: link.bookmark, head: id, local: DriveFolder.checksum(Data(contentsOf: file)))
      )
    } catch { message = error.localizedDescription }
  }
  @Published var versions = [StudyVersion]()
  @Published var preview: Preview?
  @Published var busy = false
  @Published private(set) var linked = false
  @Published var conflict = false
  let file: URL
  let config: URL
  private var job: Task<Void, Never>?
  private var pending = false
  private var link: Link?
  nonisolated let google: (any GoogleProgressSignIn)?
  init(file: URL, google: (any GoogleProgressSignIn)? = nil) {
    self.google = google
    self.file = file
    config = file.appendingPathExtension("drive")
    link = try? JSONDecoder().decode(Link.self, from: Data(contentsOf: config))
    linked = link != nil
  }
  func update(_ value: Link) throws {
    try FileManager.default.createDirectory(
      at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(value).write(to: config, options: [.atomic, .completeFileProtection])
    link = value
    linked = true
  }
  func connect(_ url: URL) {
    guard !busy else { return }
    do {
      guard url.startAccessingSecurityScopedResource() else { throw DriveFolder.invalid }
      defer { url.stopAccessingSecurityScopedResource() }
      _ = try DriveFolder(url)
      try update(
        Link(
          bookmark: try url.bookmarkData(
            options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)))
      conflict = false
      versions = []
      schedule(now: true)
    } catch { message = error.localizedDescription }
  }
  func disconnect() {
    guard !busy else { return }
    do {
      try FileManager.default.removeItem(at: config)
      job?.cancel()
      link = nil
      linked = false
      versions = []
      preview = nil
      conflict = false
      message = tr("Disconnected. Saved copies are unchanged.", "已断开，现有副本已保留。")
    } catch { message = error.localizedDescription }
  }
  func connectGoogle() async throws {
    guard let google, !busy, !linked else { throw DriveFolder.invalid }
    let id = try await google.signIn()
    guard !id.isEmpty, !linked, !busy else { throw DriveFolder.invalid }
    try update(Link(bookmark: Data(), googleAccountID: id))
    schedule(now: true)
  }
  nonisolated private func access<T>(_ link: Link, _ work: (any ProgressProvider) throws -> T)
    throws -> T
  {
    if let id = link.googleAccountID {
      guard let google else {
        throw Problem(tr("Google Sign-In is unavailable.", "暂时无法使用 Google 登录。"))
      }
      return try work(google.provider(accountID: id))
    }
    let bookmark = link.bookmark
    var stale = false
    let url = try URL(
      resolvingBookmarkData: bookmark, options: .withoutUI, relativeTo: nil,
      bookmarkDataIsStale: &stale)
    guard !stale, url.startAccessingSecurityScopedResource() else {
      throw Problem(tr("Reconnect your iCloud Drive folder.", "请重新选择 iCloud 云盘文件夹。"))
    }
    defer { url.stopAccessingSecurityScopedResource() }
    return try work(DriveFolder(url))
  }
  func schedule(now: Bool = false) {
    guard linked else { return }
    if busy {
      pending = true
      return
    }
    job?.cancel()
    message = tr("Checking iCloud Drive…", "正在检查 iCloud 云盘…")
    job = Task {
      if !now { try? await Task.sleep(for: .seconds(12)) }
      guard !Task.isCancelled else { return }
      await run()
    }
  }
  func run(choosingLocal heads: Set<UUID>? = nil) async {
    guard let link, !busy else { return }
    busy = true
    defer {
      busy = false
      if pending {
        pending = false
        schedule()
      }
    }
    let file = file
    do {
      let result = try await Task.detached(priority: .utility) {
        () -> ([StudyVersion], Link, Bool) in
        try self.access(link) { provider in
          let versions = try provider.versions()
          let current = StudyVersion.heads(versions)
          let expected = heads ?? Set([link.head].compactMap { $0 })
          if current != expected { return (versions, link, true) }
          guard FileManager.default.fileExists(atPath: file.path) else {
            return (versions, link, false)
          }
          let bytes = try Data(contentsOf: file)
          let local = DriveFolder.checksum(bytes)
          guard heads != nil || local != link.local else { return (versions, link, false) }
          let archive = try JSONDecoder().decode(Archive.self, from: bytes)
          let saved = try provider.append(archive, replacing: current)
          return (
            [saved] + versions, Link(bookmark: link.bookmark, head: saved.id, local: local), false
          )
        }
      }.value
      try update(result.1)
      versions = result.0
      conflict = result.2
      if conflict {
        message = tr(
          "Different progress found. Choose a copy below. Both are kept.",
          "发现不同的学习进度。请选择要使用的副本，原记录会保留。")
      } else if let head = versions.first(where: { $0.id == result.1.head }) {
        let stamp = head.date.formatted(date: .abbreviated, time: .shortened)
        message =
          head.uploaded
          ? tr("Uploaded to iCloud · ", "iCloud 已上传 · ") + stamp
          : tr("Saved in Drive. Upload pending · ", "已写入云盘目录，等待上传 · ") + stamp
      } else {
        message = tr("Ready for your first session.", "首次学习后自动备份。")
      }
    } catch { message = error.localizedDescription }
  }
  func review(_ version: StudyVersion, revision: Int) async {
    guard !busy else { return }
    if recovery.contains(version) {
      do {
        let data = try DriveFolder(recoveryFolder, requireCloud: false).read(version)
        preview = Preview(
          data: data, revision: revision, version: version, heads: StudyVersion.heads(versions))
      } catch { message = error.localizedDescription }
      return
    }
    guard let link else { return }
    busy = true
    defer {
      busy = false
      if pending {
        pending = false
        schedule()
      }
    }
    do {
      let value = try await Task.detached {
        try self.access(link) { try $0.read(version) }
      }.value
      preview = Preview(
        data: value, revision: revision, version: version, heads: StudyVersion.heads(versions))
    } catch { message = error.localizedDescription }
  }
  func restore(_ item: Preview, store: Store) async {
    guard store.restoreStudy(item.data, revision: item.revision) else {
      message = tr("Progress changed. Open the copy again.", "进度已变更，请重新打开副本。")
      return
    }
    if linked {
      job?.cancel()
      await run(choosingLocal: item.heads)
    } else {
      message = tr("Restored on this iPhone.", "已在本机恢复。")
    }
  }
}

struct SyncPanel: View {
  @EnvironmentObject var store: Store
  @ObservedObject var sync: StudySync
  @State private var picking = false
  @State private var chooseLocal = false
  @State private var disconnect = false
  var body: some View {
    Form {
      Section {
        HStack(spacing: 14) {
          Image(systemName: "icloud").font(.title2).foregroundStyle(Color.sea)
            .frame(width: 46, height: 46).background(Color.mist, in: Circle())
          VStack(alignment: .leading, spacing: 4) {
            Text("iCloud Drive").font(.headline)
            Text(sync.linked ? tr("Connected", "已连接") : tr("On this iPhone only", "仅保存在本机")).font(
              .subheadline
            ).foregroundStyle(.secondary)
          }
        }
        Text(
          tr(
            "Use a private folder in iCloud Drive. Your progress, plans, notes and lessons sync there. Chats, keys and photos stay on this iPhone.",
            "请选择个人 iCloud 云盘中的私人文件夹。学习进度、计划、笔记和教材会存入该目录。聊天记录、密钥和图片只留在本机。")
        ).font(.footnote)
        if !sync.message.isEmpty { Text(sync.message).foregroundStyle(Color.sea) }
        if sync.busy { ProgressView() }
        if sync.linked {
          Button(tr("Sync now", "立即同步")) { sync.schedule(now: true) }
          if sync.conflict {
            Button(tr("Keep this iPhone’s progress", "使用这台 iPhone 的进度")) { chooseLocal = true }
          }
          Button(tr("Disconnect", "断开连接")) { disconnect = true }
        }
        Button(
          sync.linked
            ? tr("Change folder", "更换文件夹") : tr("Choose iCloud Drive folder", "选择 iCloud 云盘文件夹")
        ) { picking = true }
        .accessibilityIdentifier("choose-drive")
      }.disabled(sync.busy)
      if !sync.versions.isEmpty {
        Section(tr("Saved versions", "历史副本")) {
          ForEach(sync.versions) { version in
            Button {
              Task { await sync.review(version, revision: store.data.revision) }
            } label: {
              Label(
                version.date.formatted(date: .abbreviated, time: .standard),
                systemImage: version.uploaded ? "checkmark.icloud" : "icloud")
            }
          }
        }.disabled(sync.busy)
      }
      if !sync.recovery.isEmpty {
        Section(tr("Before restoring · On this iPhone", "恢复前的本机副本")) {
          ForEach(sync.recovery) { version in
            Button(version.date.formatted(date: .abbreviated, time: .standard)) {
              Task { await sync.review(version, revision: store.data.revision) }
            }
          }
        }.disabled(sync.busy)
      }
    }.scrollContentBackground(.hidden).background(Color.paper)
      .navigationTitle(tr("Study progress", "学习进度"))
      .onAppear {
        sync.refreshRecovery()
        sync.schedule(now: true)
      }
      .task(id: sync.versions.first?.id) {
        for delay in [3, 8, 18] {
          try? await Task.sleep(for: .seconds(delay))
          guard !Task.isCancelled, !sync.conflict, sync.versions.first?.uploaded == false else {
            return
          }
          sync.schedule(now: true)
        }
      }
      .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
        if case .success(let url) = result { sync.connect(url) }
      }
      .alert(item: $sync.preview) { preview in
        Alert(
          title: Text(tr("Restore this copy?", "恢复这个副本？")),
          message: Text(
            tr(
              "\(preview.data.attempts.count) attempts · \(preview.data.saved.count) saved. Your current progress will be backed up on this device.",
              "\(preview.data.attempts.count) 次练习，\(preview.data.saved.count) 个收藏。当前进度将先备份到本机。")),
          primaryButton: .default(Text(tr("Restore", "恢复"))) {
            Task { await sync.restore(preview, store: store) }
          },
          secondaryButton: .cancel())
      }
      .confirmationDialog(
        tr("Use this iPhone’s progress and keep previous versions?", "使用本机进度并保留历史副本？"),
        isPresented: $chooseLocal, titleVisibility: .visible
      ) {
        Button(tr("Use this iPhone", "使用本机进度")) {
          Task { await sync.run(choosingLocal: StudyVersion.heads(sync.versions)) }
        }
      }
      .confirmationDialog(
        tr("Stop syncing? Copies in iCloud Drive will be kept.", "停止同步？iCloud 云盘的副本会保留。"),
        isPresented: $disconnect, titleVisibility: .visible
      ) {
        Button(tr("Disconnect", "断开连接")) { sync.disconnect() }
      }
  }
}

// The paired Mac writes only an inbox. The app remains the only writer of
// practice.json. The revision check also covers edits made during transfer.
struct MacEnvelope: Codable {
  let parent: UUID?
  let revision: Int
  let source: String
  let study: Archive
}
struct PhoneChanges: Encodable {
  let parent: UUID
  let revision: Int
  let attempts: [Attempt]
  let plan: Plan
  let saved: Set<String>
  let notes: [String: String]
  let answers: [String: [Int]]
  let answerDates: [String: [String]]
  let source: String
}
extension Store {
  var pendingMacReading: Material? {
    guard let mac = data.mac, mac.day == today, let id = mac.article,
      let m = index[id], m.kind == .reading,
      (data.answers[id]?.count ?? 0) < (m.quiz?.count ?? 0) else { return nil }
    return m
  }

  func publishForMac() {
    guard let mac = data.mac else { return }
    let changes = PhoneChanges(parent: mac.id, revision: data.revision,
      attempts: data.attempts.filter { $0.macCredit == nil }, plan: data.plan.sharedPlan,
      saved: data.saved, notes: data.notes, answers: data.answers,
      answerDates: data.answerDates ?? [:], source: learner.source)
    do {
      try JSONEncoder().encode(changes).write(to: file.appendingPathExtension("outbox"),
        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    } catch { self.error = error.localizedDescription }
  }

  func receiveMacStudy() {
    let inbox = file.appendingPathExtension("inbox")
    guard ready, !locked, !drive.busy, round == nil, !presentingAgent, data.pending == nil,
      FileManager.default.fileExists(atPath: inbox.path),
      let bytes = try? Data(contentsOf: inbox), bytes.count <= 25_000_000,
      let packet = try? JSONDecoder().decode(MacEnvelope.self, from: bytes),
      let mac = packet.study.mac, packet.parent == data.mac?.id, packet.revision == data.revision,
      data.revision < Int.max - 1, mac.id != packet.parent else { return }
    var next = packet.study
    let ids = Set(next.attempts.map(\.id))
    let available = Set(base.map(\.id)).union(next.materials.map(\.id))
    guard next.plan.valid, Day.date(mac.day) != nil, ids.count == next.attempts.count,
      next.attempts.allSatisfy({ $0.macCredit != nil && available.contains($0.item)
        && (1...3).contains($0.rating) && Day.date($0.day) != nil }),
      next.memory.allSatisfy({ k, r in
        k == Memory.key(r.item,r.mode) && available.contains(r.item) && Day.date(r.due) != nil
          && (1...3).contains(r.rating) && (0.001...1e9).contains(r.state.s) && (1...10).contains(r.state.d)
      }),
      Set(next.materials.map(\.id)).count == next.materials.count,
      next.answers.values.allSatisfy({ $0.allSatisfy { (0...2).contains($0) } }),
      mac.tasks.values.joined().allSatisfy({ available.contains($0) })
    else { return }
    let initial = data.mac == nil
    if initial {
      do { try drive.preserve(data) } catch { self.error = error.localizedDescription; return }
    } else {
      guard data.attempts.allSatisfy({ ids.contains($0.id) || $0.macCredit == nil }) else { return }
      let pending = data.attempts.filter { !ids.contains($0.id) }
      next.attempts += pending
      for a in pending {
        let key = Memory.key(a.item, a.mode)
        if let local = data.memory[key] { next.memory[key] = local }
      }
    }
    // Phone-only lists, lessons, conversations and recordings stay on this phone.
    let replaced = Set(next.materials.map(\.id))
    next.materials += data.materials.filter { !replaced.contains($0.id) }
    next.lists = (next.lists ?? [:]).merging(data.lists ?? [:]) { mac, _ in mac }
    next.saved.formUnion(data.saved.subtracting(available))
    for (id,note) in data.notes where !available.contains(id) { next.notes[id] = note }
    for (id,answers) in data.answers where !available.contains(id) { next.answers[id] = answers }
    next.completed.formUnion(data.completed)
    next.course = data.course
    next.clips = data.clips
    next.exampleTopic = data.exampleTopic
    next.messages = data.messages
    next.askHistory = data.askHistory
    next.askHistory?.receiptOwner = nil
    next.live = data.live
    next.pastChats = data.pastChats
    next.plan.personal = data.plan.personal
    next.studyEvents = data.studyEvents
    next.plan.level = data.plan.level
    next.plan.goal = data.plan.goal
    next.plan.interest = data.plan.interest
    next.learner = data.learner ?? LearningState()
    if initial || next.learner?.source != packet.source {
      next.learner?.source = packet.source
      next.learner?.blend = nil
    }
    next.revision = data.revision + 1
    next.imported = true
    if save(next, library: true) {
      // Never delete a newer delivery that arrived while we were saving.
      if (try? Data(contentsOf: inbox)) == bytes { try? FileManager.default.removeItem(at: inbox) }
    }
  }
}
