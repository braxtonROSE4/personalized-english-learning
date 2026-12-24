import SwiftUI

/// Use the exact visible queue. Do not advance the planner or skip ahead past
/// hidden / ineligible cards to fill the window.
struct CardLookahead: ViewModifier {
  static let depth = 3
  let cards: ArraySlice<TaskCard>
  var sentence: String? = nil
  var active = true
  @EnvironmentObject private var store: Store
  @Environment(\.scenePhase) private var phase
  @AppStorage(CardService.enabled, store: Preferences.current) private var enabled = false
  @AppStorage(CardService.address, store: Preferences.current) private var server = ""
  @AppStorage(PhotoAgent.refresh, store: Preferences.current) private var revision = 0
  @State private var owner = UUID()

  private struct Plan: Equatable {
    var server: String
    var sources: [String]
    var items: [Material]
  }

  static func window(_ cards: ArraySlice<TaskCard>, sentence: String?,
                     allowed: (Material) -> Bool) -> [Material] {
    cards.prefix(depth + 1).enumerated().compactMap { index, card in
      guard card.mode == .meaning, card.item.isTerm else { return nil }
      var item = card.item
      if index == 0, let sentence { item.example = sentence }
      return allowed(item) ? item : nil
    }
  }

  private var plan: Plan? {
    guard active, enabled, phase == .active, !server.isEmpty else { return nil }
    let prefs = Preferences.current
    let sources = prefs.stringArray(forKey: SpokenArchive.key) ?? SpokenArchive.allChoices
    guard !sources.isEmpty else { return nil }
    _ = revision // Also refresh after hiding or restoring an individual picture.
    let items = Self.window(cards, sentence: sentence) { item in
      !prefs.bool(forKey: PhotoBrief.hiddenKey(item)) && store.realLine(item) == nil
    }
    return items.isEmpty ? nil : Plan(server: server, sources: sources, items: items)
  }

  func body(content: Content) -> some View {
    let next = plan
    let id = owner
    content.task(id: next) {
      guard !Task.isCancelled else { return }
      if let next {
        await CardService.shared.prefetch(next.items, server: next.server, sources: next.sources, owner: id)
      } else {
        await CardService.shared.stopPrefetch(owner: id)
      }
    }.onDisappear {
      Task { await CardService.shared.stopPrefetch(owner: id) }
    }
  }
}
