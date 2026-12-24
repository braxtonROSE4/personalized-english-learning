import CoreText
import SwiftUI

extension Font {
  static func registerEditorial() {
    for weight in [430, 490, 540] {
      let url = Editions.root.appendingPathComponent("Fonts/PracticeEditorial\(weight).ttf")
      CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
  }
  static func editorial(_ size: CGFloat, italic: Bool = false, relativeTo: Font.TextStyle = .body)
    -> Font
  {
    .custom(
      "PracticeEditorial" + (italic ? "490" : (size >= 23 ? "540" : "430")), size: size,
      relativeTo: relativeTo)
  }
}
enum InkUI {
  static let paper = Color.paper
  static let green = Color.adaptive(0xd8edae, 0x31482d)
  static let blue = Color.adaptive(0xd1e9fb, 0x254359)
  static let yellow = Color.adaptive(0xffefa9, 0x544329)
  static let purple = Color.adaptive(0xe9e1f8, 0x443858)
  static func read(_ size: CGFloat) -> Font {
    .custom("PracticeEditorial430", size: size, relativeTo: size >= 30 ? .largeTitle : .body)
  }
}
struct InkMark: View {
  var size: CGFloat
  var mood = "rest"
  var body: some View {
    AgentOrb(mood: mood).frame(width: size, height: size)
  }
}
struct AgentOrb: View {
  var mood = "rest"
  private static let images = ["rest", "happy", "look"].reduce(into: [String: UIImage]()) {
    map, name in
    map[name] = UIImage(
      contentsOfFile: Editions.root.appendingPathComponent("Ink/A-Ink-\(name).png").path)
  }
  @Environment(\.colorScheme) private var theme
  var body: some View {
    Image(uiImage: Self.images[mood] ?? Self.images["rest"] ?? UIImage())
      .resizable().scaledToFit()
      .background { if theme == .dark { Circle().fill(.white.opacity(0.72)) } }
      .accessibilityHidden(true)
  }
}
extension View {
  func headerIcon() -> some View {
    frame(width: 44).headerPill()
  }

  func headerPill(expanded: Bool = false) -> some View {
    font(.subheadline.weight(.medium)).lineLimit(1).foregroundStyle(Color.ink)
      .frame(minWidth: expanded ? 0 : nil, maxWidth: expanded ? .infinity : nil, minHeight: 44)
      .background(Color.sheet, in: Capsule())
      .overlay(Capsule().strokeBorder(Color.ink.opacity(0.09), lineWidth: 0.8))
      .contentShape(Capsule())
  }
}

struct InkAgentButton: View {
  @EnvironmentObject var s: Store
  var shelf: ShelfFocus = .all
  var expanded = false
  var body: some View {
    Button {
      s.openPageAgent(shelf: shelf)
    } label: {
      HStack(spacing: 5) {
        InkMark(size: 28)
        Text("Ask")
      }.padding(.leading, expanded ? 4 : 10).padding(.trailing, expanded ? 8 : 14)
        .headerPill(expanded: expanded)
    }.buttonStyle(.plain).fixedSize(horizontal: !expanded, vertical: true)
      .accessibilityLabel("Ask")
      .accessibilityIdentifier("global-agent")
  }
}
struct InkPaper: View {
  let color: Color
  var radius: CGFloat = 24
  private static let texture: UIImage = {
    let size = CGSize(width: 192, height: 192)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
      let c = renderer.cgContext
      var seed: UInt64 = 1913
      for _ in 0..<11500 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        let x = CGFloat((seed >> 16) % 192)
        let y = CGFloat((seed >> 32) % 192)
        c.setFillColor(
          (seed & 1 == 0 ? UIColor.black : UIColor.white).withAlphaComponent(0.052).cgColor)
        c.fillEllipse(in: CGRect(x: x, y: y, width: CGFloat(1 + seed % 4), height: 0.85))
      }
    }
  }()
  var body: some View {
    color.overlay(Image(uiImage: Self.texture).resizable(resizingMode: .tile).opacity(0.62))
      .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
      .allowsHitTesting(false)
  }
}
struct InkSlip: View {
  var color: Color
  var body: some View {
    InkPaper(color: color, radius: 22)
      .overlay(alignment: .bottomTrailing) {
        UnevenRoundedRectangle(
          topLeadingRadius: 17, bottomLeadingRadius: 1, bottomTrailingRadius: 19,
          topTrailingRadius: 1
        )
        .fill(
          LinearGradient(
            colors: [Color.sheet.opacity(0.87), color], startPoint: .topLeading,
            endPoint: .bottomTrailing)
        )
        .frame(width: 23, height: 21).shadow(color: .black.opacity(0.08), radius: 2, y: -1)
      }
  }
}
struct PhotoCrop {
  let size: CGSize, center: CGPoint
  init(source: CGSize, viewport: CGSize, focus: CGPoint, target: CGPoint = CGPoint(x: 0.5, y: 0.5))
  {
    let scale = max(viewport.width / max(1, source.width), viewport.height / max(1, source.height))
    let w = source.width * scale
    let h = source.height * scale
    size = CGSize(width: w, height: h)
    center = CGPoint(
      x: w / 2 + min(0, max(viewport.width - w, target.x * viewport.width - focus.x * w)),
      y: h / 2 + min(0, max(viewport.height - h, target.y * viewport.height - focus.y * h)))
  }
}
struct PhotoPlate: View {
  @EnvironmentObject private var s: Store
  @Environment(\.colorScheme) private var scheme
  @AppStorage(PhotoAgent.automatic, store: Preferences.current) private var online = false
  @AppStorage(PhotoAgent.refresh, store: Preferences.current) private var version = 0
  private let topic: String, context: String, softened: Bool
  private var caption: Binding<PhotoCredit?>?
  private var item: Material?
  private var hint: String?
  @State private var frame: PhotoFrame?
  @State private var identity = ""
  init(topic: String, context: String, softened: Bool = false, photoSubject: String? = nil) {
    self.hint = photoSubject
    self.topic = topic
    self.context = context
    self.softened = softened
  }
  init(item: Material, softened: Bool = false, caption: Binding<PhotoCredit?>? = nil) {
    self.caption = caption
    topic = item.topic ?? ""
    context = item.title
    self.item = item
    self.softened = softened
  }
  private var brief: PhotoBrief? {
    if let item {
      if item.kind == .word { return s.photoBrief(item) }
      return .forItem(item, interests: s.interests, day: s.today)
    }
    return .plan(topic: topic, context: context, interests: s.interests, day: s.today, hint: hint)
  }
  var body: some View {
    let b = brief
    let key = (b?.cacheKey ?? "") + "-\(online)-\(version)-\(s.today)"
    let photo = identity == key ? frame : nil
    GeometryReader { g in
      let w = g.size.width
      let h = g.size.height
      ZStack(alignment: .topLeading) {
        LinearGradient(
          colors: [Color.mist, .foam, Color.sea.opacity(0.13)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
        if let photo {
          let detail = photo.credit
          let car = b?.year != nil && b?.subject != "max-verstappen"
          let face = b?.subject == "max-verstappen" && detail.id != "verstappen-zandvoort"
          let pane = softened ? (car ? 0.57 : 0.65) : 1.0
          let pw = w * pane
          // Wide track shots often have advertising above the car. Centre the
          // clear band on the detected bodywork and soften the rest.
          let wide =
            detail.focalScale != nil && photo.image.size.width > photo.image.size.height * 1.55
          let ph = softened && car ? min(h * 0.79, pw * (wide ? 0.42 : 0.66)) : h
          let crop = PhotoCrop(
            source: photo.image.size, viewport: CGSize(width: pw, height: ph),
            focus: CGPoint(x: detail.focusX, y: detail.focusY),
            target: CGPoint(x: softened ? (car ? 0.5 : 0.62) : 0.5, y: face ? 0.34 : 0.5))
          if softened {
            Image(uiImage: photo.image).resizable().scaledToFill().frame(width: w, height: h)
              .clipped()
              .scaleEffect(1.18).blur(radius: 16).saturation(0.77)
          }
          Image(uiImage: photo.image).resizable().frame(
            width: crop.size.width, height: crop.size.height
          )
          .position(crop.center).frame(width: pw, height: ph).clipped()
          .mask {
            if softened {
              LinearGradient(
                colors: [.clear, .black, .black], startPoint: .leading,
                endPoint: UnitPoint(x: car ? 0.26 : 0.57, y: 0.5)
              )
              .mask {
                if car {
                  LinearGradient(
                    stops: [
                      .init(color: .clear, location: 0), .init(color: .black, location: 0.19),
                      .init(color: .black, location: 0.82), .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                } else {
                  Color.white
                }
              }
            } else {
              Color.white
            }
          }.offset(x: w - pw, y: (h - ph) * (h > 230 ? 0.54 : 0.5))
          if softened {
            let c = Color.mist
            LinearGradient(
              stops: [
                .init(color: c, location: 0.06), .init(color: c.opacity(0.97), location: 0.42),
                .init(color: c.opacity(car ? 0.86 : 0.94), location: 0.57),
                .init(color: c.opacity(0), location: car ? 0.715 : 0.795),
              ], startPoint: UnitPoint(x: 0, y: 0.37), endPoint: UnitPoint(x: 1, y: 0.56))
            LinearGradient(
              colors: [.clear, .clear, c.opacity(0.35)], startPoint: .top, endPoint: .bottom)
          }
        } else if !softened {
          Image(systemName: "book.pages").font(.title2).foregroundStyle(Color.sea.opacity(0.55))
            .frame(width: w, height: h)
        }
        if let b, b.archivePreview, let photo, let season = b.year,
          photo.credit.date.hasPrefix("\(season-1)-")
        {
          Text(String(season - 1)).font(.caption2.bold()).padding(4).background(
            .regularMaterial, in: Capsule()
          )
          .frame(width: w - 8, height: h - 8, alignment: .bottomTrailing)
        }
      }.frame(width: w, height: h).clipped()
    }.allowsHitTesting(false).accessibilityHidden(true)
      .task(id: key) {
        identity = key
        frame = nil
        caption?.wrappedValue = nil
        guard let b else { return }
        let local = await PhotoAgent.shared.local(b, remote: online)
        guard !Task.isCancelled else { return }
        if let item, item.kind == .word, WordPhotos.enabled {
          let key = WordPhotos.key(item,s.interests,s.today)
          guard let local, s.wordArt[key]?.approvedID == local.credit.id else { return }
        }
        frame = local
        caption?.wrappedValue = local?.credit
        guard online, !(item?.kind == .word && WordPhotos.enabled) else { return }
        do { try await Task.sleep(for: .milliseconds(430)) } catch { return }
        if let fresh = await PhotoAgent.shared.refresh(b), !Task.isCancelled, identity == key {
          frame = fresh
          caption?.wrappedValue = fresh.credit
        }
      }
  }
}

struct GrandPrixLink: View {
  var body: some View {
    NavigationLink {
      GrandPrixStories()
    } label: {
      HStack(spacing: 14) {
        PhotoPlate(topic: "F1", context: "Max Verstappen").frame(width: 62, height: 64)
          .clipShape(RoundedRectangle(cornerRadius: 13))
        VStack(alignment: .leading, spacing: 5) {
          Text(tr("Formula 1 · 2026", "一级方程式 · 2026")).font(.footnote.weight(.semibold))
            .foregroundStyle(Color.sea)
          Text(tr("Race day in English", "用英语聊比赛")).font(.editorial(23, relativeTo: .headline))
            .foregroundStyle(Color.ink)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.subheadline.weight(.medium))
      }.padding(11).background(Color.mist, in: RoundedRectangle(cornerRadius: 20))
    }.buttonStyle(.plain).accessibilityIdentifier("race-week")
  }
}

struct GrandPrixStories: View {
  @EnvironmentObject var s: Store
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let stories = Editions.lessons.filter { $0.id.hasPrefix("field-gp-") }
    ScrollView {
      VStack(alignment: .leading, spacing: 17) {
        Text(tr("Formula 1   /   2026", "一级方程式   /   2026")).font(.subheadline.weight(.semibold))
          .foregroundStyle(Color.sea)
        (Text(tr("Race day ", "比赛日")).font(.editorial(38, relativeTo: .largeTitle))
          + Text(tr("in English", "英语")).font(.editorial(38, italic: true, relativeTo: .largeTitle))
          .foregroundColor(.sea)).tracking(-1)
        Text(
          tr(
            "Four short reads on the Abu Dhabi finale. Photos from across the season.",
            "从四篇短文读懂阿布扎比收官战。配图取自本赛季不同场次。")
        ).font(.subheadline).foregroundStyle(.secondary)
        LazyVGrid(
          columns: Array(
            repeating: GridItem(.flexible(), spacing: 12), count: type.isAccessibilitySize ? 1 : 2),
          spacing: 15
        ) {
          ForEach(stories) { story in
            NavigationLink {
              Reader(item: story)
            } label: {
              VStack(alignment: .leading, spacing: 0) {
                Color.mist.frame(height: 130).overlay { PhotoPlate(item: story) }
                  .clipShape(RoundedRectangle(cornerRadius: 17))
                VStack(alignment: .leading, spacing: 5) {
                  Text(story.topic?.components(separatedBy: " · ").last ?? "").font(
                    .footnote.weight(.medium)
                  ).foregroundStyle(Color.sea)
                  Text(story.title).font(.editorial(20, relativeTo: .headline)).fixedSize(
                    horizontal: false, vertical: true)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
              }.frame(maxHeight: .infinity, alignment: .topLeading).background(
                Color.sheet, in: RoundedRectangle(cornerRadius: 18))
            }.buttonStyle(.plain).accessibilityIdentifier("story-" + story.id)
          }
        }
        if let m = s.index["field-f1-audio"] { StoryRow(m: m) }
        NavigationLink {
          PhotoCredits()
        } label: {
          Label(tr("Photo sources", "照片来源"), systemImage: "camera").font(.subheadline).frame(
            minHeight: 44)
        }.accessibilityIdentifier("race-credits")
      }.padding(.horizontal, 20).padding(.bottom, 30).foregroundStyle(Color.ink)
    }.canvas().navigationBarTitleDisplayMode(.inline)
  }
}
