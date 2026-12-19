import SwiftUI

struct FocusClock {
  var end: Double, paused: Int
  func left(_ time: Double) -> Int { end > 0 ? max(0, Int(ceil(end - time))) : paused }
}
struct FocusIcon: View {
  @AppStorage("focusEnd", store: Preferences.current) var end = 0.0
  @AppStorage("paused", store: Preferences.current) var paused = 0
  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { tick in
      let clock = FocusClock(end: end, paused: paused)
      Image(
        systemName: end == 0
          ? paused == 0 ? "timer" : "pause.circle"
          : clock.left(tick.date.timeIntervalSince1970) == 0
            ? "checkmark.circle.fill" : "timer.circle.fill"
      ).iconButton()
    }
  }
}
struct FocusPanel: View {
  @AppStorage("focusEnd", store: Preferences.current) var end = 0.0
  @AppStorage("paused", store: Preferences.current) var paused = 0
  @AppStorage("minutes", store: Preferences.current) var minutes = 30
  @State var duration = ""
  @FocusState var editing: Bool
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 22) {
          if end == 0 && paused == 0 {
            TextField("30", text: $duration).font(.book(.largeTitle)).multilineTextAlignment(
              .center
            ).keyboardType(.numberPad).focused($editing).accessibilityIdentifier("minutes")
            Text(tr("Minutes (1 to 1,440)", "专注时长（1 至 1440 分钟）")).foregroundStyle(.secondary)
            Button(tr("Start focus", "开始专注")) {
              guard let n = Int(duration), (1...1440).contains(n) else { return }
              editing = false
              minutes = n
              end = Date().timeIntervalSince1970 + Double(n * 60)
            }.buttonStyle(Primary()).disabled(!(1...1440).contains(Int(duration) ?? 0))
              .accessibilityIdentifier("begin-focus")
          } else {
            TimelineView(.periodic(from: .now, by: 1)) { t in
              let c = FocusClock(end: end, paused: paused)
              let left = c.left(t.date.timeIntervalSince1970)
              Text(
                left == 0
                  ? tr("Focus complete", "专注完成") : String(format: "%02d:%02d", left / 60, left % 60)
              ).font(.book(.largeTitle)).monospacedDigit()
              if left > 0 {
                Button(end == 0 ? tr("Resume", "继续") : tr("Pause", "暂停")) {
                  let now = Date().timeIntervalSince1970
                  if end == 0 {
                    end = now + Double(paused)
                    paused = 0
                  } else if c.left(now) > 0 {
                    paused = c.left(now)
                    end = 0
                  }
                }.buttonStyle(Primary()).accessibilityIdentifier("pause-focus")
              }
              Button(tr("Reset", "重置")) {
                end = 0
                paused = 0
              }.frame(minHeight: 44).accessibilityIdentifier("reset-focus")
            }
          }
        }.padding(24)
      }.canvas().navigationTitle(tr("Focus timer", "专注计时")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "完成")) { close() } }
          ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button(tr("Done", "完成")) { editing = false }
          }
        }
    }.onAppear { duration = String(minutes) }
  }
  @Environment(\.dismiss) var close
}
