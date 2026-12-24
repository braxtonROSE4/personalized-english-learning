import UIKit
import XCTest
@testable import EnglishPractice

final class CardAccessTests: XCTestCase {
  func testCardOrigins() {
    XCTAssertTrue(CardService.allowedOrigin("https://braxli-english-cards.pages.dev"))
    XCTAssertTrue(CardService.allowedOrigin("https://gallery.example.workers.dev"))
    for url in ["https://another.pages.dev", "https://braxli-english-cards.pages.dev.invalid",
                "https://braxli-english-cards.pages.dev/redirect", "http://braxli-english-cards.pages.dev",
                "https://gallery.example.workers.dev\n"] {
      XCTAssertFalse(CardService.allowedOrigin(url))
    }
  }

  func testCardAccessRejectsUnsignedSettings() {
    let invalid = Data(repeating: 0, count: 128)
    XCTAssertThrowsError(try CardService.access(invalid))
    XCTAssertThrowsError(try CardService.access(Data()))
    XCTAssertThrowsError(try CardService.access(Data(repeating: 0, count: 2048)))
  }

  func testIllustrationsCannotClaimExternalProvenance() throws {
    func row(_ url: String) throws -> InkShelf.Row {
      let data = try JSONSerialization.data(withJSONObject: [
        "word":"example", "fingerprint":"lesson", "family":"a", "original":"a",
        "digest":"a", "start":0, "size":100, "illustration":true,
        "line":["series":"English Practice","title":"Example","quote":"",
          "track":"diagram","ms":0,"episode":"","picture":"","url":url] as [String:Any]
      ])
      return try JSONDecoder().decode(InkShelf.Row.self,from:data)
    }
    XCTAssertTrue(InkShelf.isDiagram(try row("englishpractice://illustrations/lesson")))
    XCTAssertFalse(InkShelf.isDiagram(try row("englishpractice://illustrations/other")))
    XCTAssertFalse(InkShelf.isDiagram(try row("https://example.org/lesson")))
  }
}

extension CardAccessTests {
  @MainActor func testCardLookaheadUsesQueueOrder() {
    let cards = ["one","two","three","four","five","six"].map {
      TaskCard(item: Material(id: $0, kind: .word, title: $0, body: "meaning", example: "example"), mode: .meaning)
    }
    let home = CardLookahead.window(cards[...], sentence: "changed") { $0.id != "two" }
    XCTAssertEqual(home.map(\.id), ["one","three","four"])
    XCTAssertEqual(home.first?.firstExample, "changed")
    XCTAssertEqual(home.last?.firstExample, "example")
    var round = cards
    round[2] = TaskCard(item: cards[2].item, mode: .listen)
    let next = CardLookahead.window(round.dropFirst(), sentence: nil) { _ in true }
    XCTAssertEqual(next.map(\.id), ["two","four","five"])
    XCTAssertEqual(CardLookahead.window(cards.suffix(1), sentence: nil) { _ in true }.map(\.id), ["six"])
    XCTAssertTrue(CardLookahead.window([], sentence: nil) { _ in true }.isEmpty)
  }
}

private actor PictureNetwork {
  private(set) var requests: [URL] = []
  private(set) var cancelled: [URL] = []
  func read(_ url: URL) async throws -> Data {
    requests.append(url)
    do {
      try await Task.sleep(for: .milliseconds(150))
      return Data() // A missing image is still a cacheable response.
    } catch {
      cancelled.append(url)
      throw error
    }
  }
  func waitForRequests(_ count: Int) async throws {
    for _ in 0..<200 where requests.count < count {
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertGreaterThanOrEqual(requests.count, count)
  }
}

extension CardAccessTests {
  func testCardFlightPromotion() async throws {
    let network = PictureNetwork()
    let client = CardService(transport: { try await network.read($0) })
    let host = "https://example.org"
    let items = ["first","next","last","four","five"].map {
      Material(id: $0, kind: .word, title: $0, body: "meaning")
    }
    let owner = UUID()
    await client.prefetch(items, server: host, sources: ["Memes"], owner: owner)
    try await network.waitForRequests(4)
    await client.prefetch(Array(items.dropFirst()), server: host, sources: ["Memes"], owner: owner)
    async let first = client.picture(for: items[1], server: host, sources: ["Memes"])
    async let second = client.picture(for: items[1], server: host, sources: ["Memes"])
    _ = try await (first, second)
    _ = try await client.picture(for: items[1], server: host, sources: ["Memes"])
    let requests = await network.requests
    XCTAssertEqual(requests.count, 5)
    XCTAssertEqual(Set(requests).count, 5)
    let cancelled = await network.cancelled
    XCTAssertEqual(cancelled.map(\.lastPathComponent), [try XCTUnwrap(WordArtPolicy.fingerprint(items[0]))])
  }

  func testCardWindowStopsAndClears() async throws {
    let network = PictureNetwork()
    let client = CardService(transport: { try await network.read($0) })
    let item = Material(id: "one", kind: .word, title: "one", body: "meaning")
    let host = "https://example.org"
    let owner = UUID()
    await client.prefetch([item], server: host, sources: [], owner: owner)
    await client.prefetch([item], server: "http://example.org", sources: ["Memes"], owner: owner)
    let before = await network.requests
    XCTAssertTrue(before.isEmpty)
    await client.prefetch([item, item], server: host, sources: ["Memes"], owner: owner)
    try await network.waitForRequests(1)
    await client.stopPrefetch(owner: owner)
    _ = try await client.picture(for: item, server: host, sources: ["Memes"])
    await client.clear()
    _ = try await client.picture(for: item, server: host, sources: ["Memes"])
    let starts = await network.requests
    XCTAssertEqual(starts.count, 3)
    let cancelled = await network.cancelled
    XCTAssertEqual(cancelled.count, 1)
  }
}

extension CardAccessTests {
  func testReadyCardCacheLimits() throws {
    var cache = CardService.ReadyCache()
    func picture(_ size: Int) throws -> CardService.Picture {
      // A grayscale solid fill may use only one byte per pixel on iOS.
      let bitmap = try XCTUnwrap(CGContext(data: nil, width: size, height: size,
        bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      let image = UIImage(cgImage: try XCTUnwrap(bitmap.makeImage()))
      let credit = PhotoCredit(id: "demo", author: "", license: "", licenseURL: "", source: "",
        title: "", date: "", subject: "", filename: "", focusX: 0.5, focusY: 0.5)
      return CardService.Picture(frame: PhotoFrame(image: image, credit: credit), cue: "demo", line: nil)
    }
    let small = try picture(100)
    for n in 0..<4 { cache.insert(small, key: String(n)) }
    XCTAssertNotNil(cache.get("0"))
    cache.insert(small, key: "4")
    XCTAssertNil(cache.get("1"))
    XCTAssertEqual(cache.count, 4)
    let large = try picture(1200)
    for n in 5...8 { cache.insert(large, key: String(n)) }
    XCTAssertLessThanOrEqual(cache.bytes, 12_000_000)
    XCTAssertLessThanOrEqual(cache.count, 2)
    XCTAssertEqual(cache.bytes, 11_520_000)
    XCTAssertNotNil(cache.get("8"))
  }
}

extension CardAccessTests {
  @MainActor func testCardWindowLatency() async throws {
    guard ProcessInfo.processInfo.environment["RUN_CARD_WINDOW"] == "1" else {
      throw XCTSkip("Requires the local picture latency fixture")
    }
    let library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: Store.resource("library.json")))
    let words = ["chicane","grip","ablation","workflow","workspace","resolution"]
    let items = try words.map { word in try XCTUnwrap(library.items.first { $0.id == "单词/" + word }) }
    let client = CardService()
    let host = "http://127.0.0.1:8784"
    let owner = UUID()
    for index in items.indices {
      let item = items[index]
      await client.prefetch(Array(items[index...]), server: host, sources: SpokenArchive.allChoices, owner: owner)
      let start = ProcessInfo.processInfo.systemUptime
      let image = try await client.picture(for: item, server: host, sources: SpokenArchive.allChoices)
      let elapsed = ProcessInfo.processInfo.systemUptime - start
      print("Card latency", item.title, elapsed)
      XCTAssertNotNil(image?.frame.image.cgImage)
      if index > 0 { XCTAssertLessThan(elapsed, 0.1, item.title) }
      if index < items.count - 1 { try await Task.sleep(for: .milliseconds(600)) }
    }
    await client.stopPrefetch(owner: owner)
  }
}
