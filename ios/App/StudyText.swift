import SwiftUI
import UIKit

struct SubpageBack: View {
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    Button {
      dismiss()
    } label: {
      Image(systemName: "chevron.left").headerIcon()
    }.buttonStyle(.plain).accessibilityLabel(tr("Back", "返回")).accessibilityIdentifier(
      "subpage-back")
  }
}

// A single tap looks up a word. Native text selection keeps the system copy
// actions and adds an in-app action for a whole phrase, including punctuation.
struct StudyText: View {
  let text: String, source: String, size: CGFloat, centered: Bool, highlight: String
  let entryStyle: Bool
  let onLookup: ((String) -> Void)?
  @State private var lookup: Lookup?
  @EnvironmentObject private var audio: Speaker
  init(
    _ text: String, source: String = "", size: CGFloat = 18, centered: Bool = false,
    highlight: String = "", entryStyle: Bool = false, onLookup: ((String) -> Void)? = nil
  ) {
    self.text = text
    self.source = source
    self.size = size
    self.centered = centered
    self.highlight = highlight
    self.entryStyle = entryStyle
    self.onLookup = onLookup
  }
  var body: some View {
    SelectableStudyLine(
      value: text, size: size, centered: centered, highlight: highlight, entryStyle: entryStyle
    ) {
      term, _ in
      guard !term.clean.isEmpty else { return }
      audio.stop()
      onLookup?(term)
      lookup = Lookup(word: term, sentence: text)
    }.fixedSize(horizontal: false, vertical: true)
      .sheet(item: $lookup) { l in
        NavigationStack {
          DictionaryView(query: l.word, sentence: l.sentence, encounter: l.word, origin: source)
            .toolbar { Close() }
        }.presentationDetents([.large])
      }
  }
}

extension EnvironmentValues {
  @Entry var studyAccent = Color.adaptive(0x166692, 0x91d6ff)
}

struct SelectableStudyLine: UIViewRepresentable {
  @Environment(\.studyAccent) private var studyAccent
  let value: String, size: CGFloat, centered: Bool, highlight: String
  let entryStyle: Bool
  let pick: (String, Int) -> Void
  var extraActions: ((Int) -> [UIMenuElement])?
  var decorate: ((NSMutableAttributedString) -> Void)?
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.colorScheme) private var scheme
  init(
    value: String, size: CGFloat, centered: Bool, highlight: String, entryStyle: Bool = false,
    pick: @escaping (String, Int) -> Void
  ) {
    self.entryStyle = entryStyle
    self.value = value
    self.size = size
    self.centered = centered
    self.highlight = highlight
    self.pick = pick
  }
  class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
    var pick: (String, Int) -> Void
    var extraActions: ((Int) -> [UIMenuElement])?
    init(_ pick: @escaping (String, Int) -> Void) { self.pick = pick }
    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
    @objc func word(_ tap: UITapGestureRecognizer) {
      guard let view = tap.view as? UITextView, view.selectedRange.length == 0 else { return }
      let point = tap.location(in: view)
      guard let pos = view.closestPosition(to: point),
        let range = view.tokenizer.rangeEnclosingPosition(
          pos, with: .word, inDirection: .storage(.forward)),
        view.firstRect(for: range).insetBy(dx: -4, dy: -4).contains(point),
        let word = view.text(in: range),
        word.range(of: "[A-Za-z]", options: .regularExpression) != nil
      else { return }
      pick(word, view.offset(from: view.beginningOfDocument, to: range.start))
    }
    func textView(
      _ textView: UITextView, editMenuForTextIn range: NSRange,
      suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
      guard range.length > 0, let valid = Range(range, in: textView.text) else { return nil }
      let phrase = String(textView.text[valid]).clean
      let action = UIAction(
        title: tr("Look up in English Practice", "在英语练习中查词"),
        image: UIImage(systemName: "text.book.closed")
      ) { [weak self] _ in self?.pick(phrase, range.location) }
      return UIMenu(children: [action] + (extraActions?(range.location) ?? []) + suggestedActions)
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(pick) }
  func makeUIView(context: Context) -> UITextView {
    let view = UITextView()
    view.isEditable = false
    view.isScrollEnabled = false
    view.backgroundColor = .clear
    view.textContainerInset = .zero
    view.textContainer.lineFragmentPadding = 0
    view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let tap = UITapGestureRecognizer(
      target: context.coordinator, action: #selector(Coordinator.word(_:)))
    tap.cancelsTouchesInView = false
    tap.delegate = context.coordinator
    view.addGestureRecognizer(tap)
    view.delegate = context.coordinator
    return view
  }
  func updateUIView(_ view: UITextView, context: Context) {
    context.coordinator.pick = pick
    context.coordinator.extraActions = extraActions
    let p = NSMutableParagraphStyle()
    p.lineSpacing = 4
    p.alignment = centered ? .center : .natural
    let font =
      size <= 17
      ? UIFont.systemFont(ofSize: size)
      : UIFont(name: "PracticeEditorial430", size: size) ?? UIFont.systemFont(ofSize: size)
    let scaled = UIFontMetrics(forTextStyle: .body).scaledFont(
      for: font, compatibleWith: view.traitCollection)
    let line = NSMutableAttributedString(
      string: value,
      attributes: [
        .font: scaled, .foregroundColor: UIColor(Color.ink), .paragraphStyle: p,
      ])
    if !highlight.isEmpty,
      let pattern = try? NSRegularExpression(
        pattern: "(?i)(?<![a-z])" + NSRegularExpression.escapedPattern(for: highlight) + "(?![a-z])"
      )
    {
      for match in pattern.matches(in: value, range: NSRange(location: 0, length: line.length)) {
        if entryStyle {
          line.addAttributes(
            [
              .foregroundColor: UIColor(studyAccent),
              .font: UIFont.systemFont(ofSize: scaled.pointSize, weight: .semibold),
            ], range: match.range)
        } else {
          line.addAttributes(
            [
              .foregroundColor: UIColor(Color.sea),
              .underlineStyle: NSUnderlineStyle.single.rawValue,
              .underlineColor: UIColor.systemYellow,
            ], range: match.range)
          break
        }
      }
    }
    decorate?(line)
    if !view.attributedText.isEqual(to: line) { view.attributedText = line }
    view.accessibilityLabel = value
  }
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
    guard let width = proposal.width, width > 0, width.isFinite else { return nil }
    return CGSize(
      width: width,
      height: ceil(
        uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
  }
}
