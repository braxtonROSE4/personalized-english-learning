import SwiftUI

struct PracticeLayout {
  let size: CGSize
  let type: DynamicTypeSize

  var compact: Bool {
    size.width < 390 || size.height < (type >= .xxLarge ? 750 : 650)
  }
  var inset: CGFloat { compact ? 14 : 20 }
  var twoRows: Bool { type.isAccessibilitySize || size.width < 350 }
  var promptSize: CGFloat {
    if compact { return type >= .xxLarge ? 18 : 21 }
    return type >= .xxLarge ? 21 : 29
  }
}

struct PracticeTabs: View {
  @EnvironmentObject private var s: Store
  @Environment(\.dynamicTypeSize) private var type
  @State private var reader: Material?
  let layout: PracticeLayout
  let plan: PracticeDay
  let current: PracticeActivity
  let select: (PracticeActivity) -> Void

  var body: some View {
    let activities = PracticeActivity.allCases
    VStack(spacing: 4) {
      if layout.twoRows {
        HStack(spacing: 4) { exercises(activities.prefix(3)) }
        HStack(spacing: 4) {
          exercises(activities.dropFirst(3))
          reading
        }
      } else {
        HStack(spacing: 4) {
          exercises(activities[...])
          reading
        }
      }
    }.buttonStyle(.plain)
      .dynamicTypeSize(...(layout.twoRows ? DynamicTypeSize.xxxLarge : .xLarge))
      .padding(4)
      .background(Color.ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
      .padding(.horizontal, layout.inset)
      .navigationDestination(item: $reader) { Reader(item: $0) }
  }

  private func exercises(_ activities: ArraySlice<PracticeActivity>) -> some View {
    ForEach(activities) { kind in
      Button { select(kind) } label: {
        label(kind.label, progress: plan.progress(kind), active: current == kind)
      }.accessibilityIdentifier("practice-" + kind.rawValue)
        .accessibilityAddTraits(current == kind ? .isSelected : [])
    }
  }

  // Keep the open article stable when answering the last question changes the next suggestion.
  private var reading: some View {
    let article = s.dayMaterial(.reading)
    let done = s.finishedToday(.reading) != nil
    let progress = done ? "1/1" : (article == nil ? tr("Library", "书库") : "0/1")
    return Button {
      if let article { reader = article } else { s.openShelf() }
    } label: {
      label(Kind.reading.label, progress: progress, active: false)
    }.accessibilityIdentifier("practice-reading")
      .accessibilityHint(article?.title ?? tr("Open Library", "打开书库"))
  }

  private func label(_ title: String, progress: String, active: Bool) -> some View {
    VStack(spacing: layout.compact ? 2 : 4) {
      Text(title).font((layout.compact ? Font.footnote : .subheadline).weight(active ? .semibold : .medium))
        .lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.72)
      Text(progress).font(.caption.monospacedDigit()).foregroundStyle(Color.ink.opacity(0.65))
    }.frame(maxWidth: .infinity, minHeight: layout.compact ? 44 : 55)
      .background(active ? Color.sheet : .clear, in: RoundedRectangle(cornerRadius: 17))
      .shadow(color: .black.opacity(active ? 0.05 : 0), radius: 3, y: 1)
      .contentShape(Rectangle())
  }
}
