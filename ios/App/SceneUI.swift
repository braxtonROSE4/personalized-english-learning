import SwiftUI

struct FavoriteSources: View {
  @Binding var value: String
  @Binding var channels: Bool
  var suggestions: String = ""
  private var suggested: [String] {
    let added = Set(Scenes.topics(value).map(\.key))
    guard added.count < 6 else { return [] }
    return Scenes.topics(suggestions).filter { !added.contains($0.key) }
  }
  var body: some View {
    DisclosureGroup {
      VStack(alignment: .leading, spacing: 12) {
        Text(
          tr(
            "Up to 6 public names. Exa receives names and short keywords and bills your key. Exa and GIPHY share 4 searches per 24 hours. Leave blank to skip.",
            "最多添加 6 个公开名称。Exa 会收到名称和简短关键词，按你的密钥计费。Exa 和 GIPHY 合计每 24 小时最多搜索 4 次。留空则不搜索。")
        )
        .font(.footnote).foregroundStyle(.secondary)
        TextField("Friends, iShowSpeed, The Office", text: $value, axis: .vertical)
          .textInputAutocapitalization(.words).autocorrectionDisabled().lineLimit(1...4)
          .padding(12).background(Color.sheet, in: RoundedRectangle(cornerRadius: 15))
          .accessibilityIdentifier("scene-names")
        Toggle(tr("Search GIPHY first for reactions","优先从 GIPHY 找反应图"),isOn:$channels)
          .accessibilityIdentifier("channel-search")
        if channels {
          Text(tr("GIPHY receives the selected name and an emotion keyword.","GIPHY 会收到选中的公开名称和表情关键词。"))
            .font(.footnote).foregroundStyle(.secondary)
        }
        if !suggested.isEmpty {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack {
              ForEach(suggested, id: \.self) { title in
                Button {
                  value = (Scenes.topics(value) + [title]).joined(separator: ", ")
                } label: {
                  Label(title, systemImage: "plus").font(.footnote.weight(.medium)).padding(
                    .horizontal, 13
                  )
                  .frame(minHeight: 44).background(Color.sheet, in: Capsule())
                }.buttonStyle(.plain)
              }
            }
          }
        }
        if !value.clean.isEmpty {
          Text(tr("Search titles · ", "公开搜索名称 · ") + Scenes.topics(value).joined(separator: " · "))
            .font(.footnote.weight(.medium))
        }
      }.padding(.vertical, 9)
    } label: {
      Label(tr("Shows & creators", "剧集与创作者"), systemImage: "film")
        .foregroundStyle(Color.ink).font(.body.weight(.medium))
    }.tint(Color.sea).accessibilityIdentifier("favorite-sources")
  }
}

struct SpokenPicker: View {
  @Binding var sources: [String]
  private func name(_ s: String) -> String {
    switch s {
    case "iShowSpeed": return tr("iShowSpeed · Streams", "iShowSpeed · 直播回放")
    case "Live tech": return tr("FOSDEM · Live replays", "FOSDEM · 直播回放")
    case "Memes" where sources.contains(InkShelf.source): return tr("Memes","梗图")
    case "Memes": return tr("Imgflip · Memes", "Imgflip · 梗图")
    case "CS50", "CS50 AI", "Fireship": return "YouTube · " + s
    default: return s
    }
  }
  var body: some View {
    DisclosureGroup {
      if InkShelf.hasManagedCache || !sources.contains(InkShelf.source) {Text(tr(
        "Ink reads public subtitles and checks frames and original lines with DeepSeek. This uses API credits and video data. Wi-Fi recommended.",
        "Ink 从公开字幕定位画面，把原句和候选图交给 DeepSeek 核对。会消耗 API 额度和视频流量，建议使用无线局域网。"))
        .font(.footnote).foregroundStyle(.secondary)
      }
      if InkShelf.auditUI { ShelfPicker(sources:$sources) }
      if !sources.contains(InkShelf.source) {
        if InkShelf.auditUI { DisclosureGroup(tr("Legacy cache","旧版素材包")) { InkCachePicker() } }
      }
      ForEach(SpokenArchive.allChoices.filter { $0 != InkShelf.source && (InkShelf.hasManagedCache || sources.contains(InkShelf.source) || !SpokenArchive.libraryChoices.contains($0)) }, id: \.self) { source in
        Toggle(name(source), isOn: Binding(get: {sources.contains(source)}, set: { on in
          sources = SpokenArchive.allChoices.filter { $0 == source ? on : sources.contains($0) }
        })).accessibilityIdentifier("spoken-" + source)
      }
      if InkShelf.hasManagedCache || !sources.contains(InkShelf.source) { Text(tr(
        "For memes, Imgflip receives selected public topics and vocabulary words (up to 48 tag pages per preparation). Separate from the Exa and GIPHY limit.",
        "开启梗图后，Ink 会用选中的公开主题和词库单词查询 Imgflip，每次准备最多读取 48 个标签页，单独计数。"))
        .font(.footnote).foregroundStyle(.secondary)
      }
    } label: {
      Label(tr("Original lines & memes", "原声例句与梗图"), systemImage:"captions.bubble")
        .foregroundStyle(Color.ink).font(.body.weight(.medium))
        .accessibilityIdentifier("spoken-picker")
    }.tint(Color.sea)
  }
}

struct SceneStrip: View {
  let frame: PhotoFrame
  let cue: String
  var line: SpokenLine? = nil
  @State private var open = false
  private var source: PhotoCredit { frame.credit }
  var body: some View {
    Button {
      open = true
    } label: {
      VStack(spacing: 9) {
        Image(uiImage: frame.image).resizable().scaledToFit().frame(maxHeight: 150)
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
          .shadow(color: .black.opacity(0.09), radius: 4, y: 2)
        HStack(spacing: 6) {
          Text(source.sourceName).lineLimit(1)
          Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption2.bold())
        }.font(.footnote.weight(.medium)).foregroundStyle(Color.adaptive(0x264663, 0xc6e5fb))
      }.frame(maxWidth: .infinity).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("open-scene")
      .accessibilityLabel(tr("View image from ", "查看来源 ") + source.sourceName)
      .sheet(isPresented: $open) {
        NavigationStack {
          ScrollView {
            VStack(alignment: .leading, spacing: 18) {
              Image(uiImage: frame.image).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .onTapGesture { zoom = true }
              if let line {
                if line.isPlayerFrame {
                  Text(line.frameCaption)
                    .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("scene-player-frame")
                } else if line.isCover {
                  Text(tr("Video cover · Third-party transcript. Open YouTube to check the moment.", "直播封面与第三方转录。点开 YouTube 核对原片。"))
                    .font(.footnote).foregroundStyle(.secondary)
                }
                Text(line.transcript).font(InkUI.read(line.isMeme ? 21 : 25)).lineSpacing(3)
                  .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("scene-quote")
              }
              if line != nil {
                Text(tr("Ink’s note","Ink 的解释")).font(.caption.weight(.semibold))
                  .foregroundStyle(Color.sea).padding(.bottom,-12)
              }
              Text(cue).font(line == nil ? InkUI.read(24) : .body)
                .foregroundStyle(line == nil ? Color.ink : Color.secondary).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("scene-cue")
              if source.subject != "screen" && !source.source.isEmpty && line == nil {
                Text(
                  tr(
                    "This example is a practice sentence. The clip illustrates the meaning.",
                    "此画面用于提示语境。练习例句由学习材料提供，不代表片中原话。")
                )
                .font(.subheadline).foregroundStyle(.secondary)
              }
              Divider()
              if let line, !line.episode.isEmpty, !line.isTVClip {
                Text(line.episode + " · " + line.stamp)
                  .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
              }
              Text(
                source.subject == "screen"
                  ? source.title
                  : source.title.components(separatedBy: " - Find & Share").first ?? source.title
              ).font(.callout.weight(.medium))
              if !source.date.isEmpty {
                Text(
                  (source.subject == "screen"
                    ? tr("Guide updated ", "文档更新于 ") : line == nil ? tr("Posted ", "片段发布于 ") : tr("Aired ", "播出于 ")) + source.date
                )
                .font(.footnote).foregroundStyle(.secondary)
              }
              if let line, let video = SpokenVideo.sources.first(where: { $0.sub == line.track }),
                let original = URL(string: video.media + "#t=" + String(line.ms/1000)) {
                Link(destination: original) {
                  Label(tr("Play recording at ", "播放原视频 ") + line.stamp, systemImage: "play.circle")
                    .font(.body.weight(.medium)).frame(minHeight:44)
                }.accessibilityIdentifier("scene-recording")
              }
              if let url = URL(string: source.source), url.scheme == "https" {
                Link(destination: url) {
                  HStack {
                    Text(line?.isTVClip == true ? tr("TVQA clip subtitles", "TVQA 片段字幕") : (line?.isPlayerFrame==true || line?.isCover==true) ? tr("Play on YouTube at ", "在 YouTube 播放 ") + (line?.stamp ?? "") : line?.series == "Friends" ? tr("MELD dialogue record", "MELD 对白记录")
                      : line?.series == "Live tech" ? tr("Open FOSDEM replay", "打开 FOSDEM 回放")
                      : url.host ?? source.author)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                  }.font(.callout.weight(.medium)).foregroundStyle(Color.ink).padding(16)
                    .background(Color.sheet, in: RoundedRectangle(cornerRadius: 17))
                }.accessibilityIdentifier("scene-original")
              }
            }.padding(20)
          }.canvas().navigationTitle(line.flatMap { $0.series == "iShowSpeed" || !$0.episode.isEmpty ? $0.series : nil } ?? source.sourceName).navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .topBarLeading) {
                Button {
                  zoom = true
                } label: {
                  Image(systemName: "plus.magnifyingglass")
                }
                .accessibilityLabel(tr("Zoom", "放大")).accessibilityIdentifier("scene-zoom")
              }
              ToolbarItem(placement: .confirmationAction) {
                Button(tr("Done", "完成")) { open = false }.accessibilityIdentifier("close-scene")
              }
            }
        }.fullScreenCover(isPresented: $zoom) {
          ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            ImageZoom(image: frame.image)
            Button {
              zoom = false
            } label: {
              Image(systemName: "xmark").foregroundStyle(.white).frame(width: 44, height: 44)
                .background(.black.opacity(0.55), in: Circle())
            }.padding().accessibilityLabel(tr("Close", "关闭")).accessibilityIdentifier("end-zoom")
          }
        }
      }
  }
  @State private var zoom = false
}

private struct ImageZoom: UIViewRepresentable {
  let image: UIImage
  class Coordinator: NSObject, UIScrollViewDelegate {
    let picture = UIImageView()
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    @objc func enlarge(_ gesture: UITapGestureRecognizer) {
      guard let scroll = gesture.view as? UIScrollView else { return }
      let p = gesture.location(in: picture)
      if scroll.zoomScale > 1 {
        scroll.setZoomScale(1, animated: true)
      } else {
        let w = scroll.bounds.width / 2.5
        let h = scroll.bounds.height / 2.5
        scroll.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
      }
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeUIView(context: Context) -> UIScrollView {
    let view = UIScrollView()
    let c = context.coordinator
    view.delegate = c
    view.maximumZoomScale = 6
    c.picture.image = image
    c.picture.contentMode = .scaleAspectFit
    c.picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    c.picture.frame = view.bounds
    view.addSubview(c.picture)
    let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.enlarge(_:)))
    tap.numberOfTapsRequired = 2
    view.addGestureRecognizer(tap)
    return view
  }
  func updateUIView(_ uiView: UIScrollView, context: Context) {}
}

// Read-only projection. Opening a picture cannot start a search, count a
// practice attempt or show the answer to an upcoming review.
struct WordImageGallery: View {
  @EnvironmentObject private var store: Store
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var size
  @State private var day = 0
  @State private var slots: [PhotoSlot]?
  @State private var ready: [Material] = []
  @State private var loading = true
  @AppStorage(WordPhotos.setting,store:Preferences.current) private var on = false
  @AppStorage(PhotoAgent.automatic,store:Preferences.current) private var online = false
  private var date: String { Day.add(store.today,day) }
  private var words: [Material] {
    (slots ?? []).filter { $0.day == date && !$0.review }.map {
      var m = $0.item
      if let example = store.photoExamples[m.id] { m.example = example }
      return m
    }
  }
  private func name(_ offset: Int) -> String {
    if offset == 0 { return tr("Today","今天") }
    if offset == 1 { return tr("Tomorrow","明天") }
    return String(Day.add(store.today,offset).suffix(5)).replacingOccurrences(of:"-",with:"/")
  }
  private var records: [WordPhotoRecord?] {
    words.map { m in
      guard store.photoBrief(m) != nil else { return nil }
      return store.wordArt[WordPhotos.key(m,store.interests,date)]
    }
  }
  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        Picker(tr("Study day","学习日期"), selection:$day) {
          ForEach(0..<3,id:\.self) { i in Text(name(i)).tag(i) }
        }.pickerStyle(.segmented).padding(.horizontal,20).padding(.top,8)
        if slots == nil || loading {
          ProgressView().frame(maxHeight:.infinity)
        } else if ready.isEmpty {
          ContentUnavailableView(tr("No images yet","还没有配图"),systemImage:"photo",
            description:Text(tr("Only clear examples for new words appear here.","这里仅展示与新词用法相符的图片。")))
        } else {
          ScrollView {
            VStack(alignment:.leading,spacing:18) {
              Text(tr("\(ready.count) images for \(words.count) new words",
                      "\(words.count) 个新词中有 \(ready.count) 个配图"))
                .font(.subheadline).foregroundStyle(.secondary)
              LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:14),
                        count:size.isAccessibilitySize ? 1 : 2),alignment:.leading,spacing:24) {
                ForEach(ready,id:\.id) { m in
                  NavigationLink {
                    WordImageDetail(item:m)
                  } label: {
                    WordImageTile(item:m)
                  }.buttonStyle(.plain).accessibilityIdentifier("gallery-" + m.title)
                }
              }
            }.padding(20)
          }.id(day)
        }
      }.canvas().navigationTitle(tr("Word images","单词图集")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement:.confirmationAction) {
            Button(tr("Done","完成")) { dismiss() }.accessibilityIdentifier("gallery-done")
          }
        }
        .task(id:store.today) { slots = await store.photoWindow() }
        .task(id:records) {
          let snapshot = words
          let entries = records
          if slots == nil { return }
          var selected = [Material]()
          for (m, record) in zip(snapshot,entries) {
            if Task.isCancelled { return }
            guard let record,let brief = record.brief, WordPhotos.enabled,
              let frame = await PhotoAgent.shared.local(brief,remote:true),
              frame.credit.id == record.approvedID else { continue }
            selected.append(m)
          }
          guard !Task.isCancelled else { return }
          ready = selected
          loading = false
        }
        .onChange(of:day) { _,_ in ready = [] }
        .onChange(of:on && online) { _,allowed in if !allowed { dismiss() } }
    }
  }
}

private struct WordImageTile: View {
  @EnvironmentObject private var store: Store
  let item: Material
  @State private var preview: UIImage?
  var body: some View {
    VStack(alignment:.leading,spacing:9) {
      Color.sheet.aspectRatio(1.42,contentMode:.fit)
        .overlay {
          if let preview {
            if store.photoBrief(item)?.subject == "scene" {
              Image(uiImage:preview).resizable().scaledToFit()
            } else {
              Image(uiImage:preview).resizable().scaledToFill()
            }
          }
        }.clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(Color.ink.opacity(0.07)))
      Text(item.title).font(InkUI.read(23)).foregroundStyle(Color.ink)
        .lineLimit(2).minimumScaleFactor(0.78).padding(.horizontal,3)
    }.task(id:store.photoBrief(item)) {
      preview = nil
      guard let record = store.wordArt[WordPhotos.key(item,store.interests,store.today)],
        let brief = store.photoBrief(item), WordPhotos.enabled,
        let frame = await PhotoAgent.shared.local(brief,remote:true),
        frame.credit.id == record.approvedID, !Task.isCancelled else { return }
      preview = await frame.image.byPreparingThumbnail(ofSize:CGSize(width:540,height:420))
    }
  }
}

private struct WordImageDetail: View {
  @EnvironmentObject private var audio: Speaker
  @EnvironmentObject private var store: Store
  let item: Material
  @State private var credit: PhotoCredit?
  var body: some View {
    ScrollView {
      VStack(alignment:.leading,spacing:24) {
        InkWordCard(item:item) { audio.play(item.title) }
        if let line = store.realLine(item) {
          StudyText(line.transcript, source:item.title, size:line.isMeme ? 21 : 25, centered:true, highlight:item.title)
          Button { audio.play(line.transcript) } label: {
            Label(tr("Read aloud", "朗读原句"), systemImage:"waveform")
              .frame(minHeight:44).padding(.horizontal,17).background(Color.sheet,in:Capsule())
          }.frame(maxWidth:.infinity).accessibilityIdentifier("line-audio")
          if !item.firstExample.isEmpty {
            DisclosureGroup(tr("Practice sentence", "练习例句")) {
              Text(item.firstExample).font(InkUI.read(22)).padding(.vertical,10)
            }
          }
        } else if !item.firstExample.isEmpty {
          Text(item.firstExample).font(InkUI.read(24)).lineSpacing(4).padding(.horizontal,8)
        }
        if let credit, !credit.isScene {
          Divider()
          Text(credit.caption).font(.footnote).foregroundStyle(.secondary)
          if let url = URL(string:credit.source),url.scheme == "https" {
            Link(destination:url) {
              Label(tr("Original photo","照片来源"),systemImage:"arrow.up.right")
            }.frame(minHeight:44)
          }
        }
      }.padding(20)
    }.canvas().navigationBarTitleDisplayMode(.inline)
      .task {
        guard WordPhotos.enabled, let b = store.photoBrief(item),
          let f = await PhotoAgent.shared.local(b,remote:true),
          f.credit.id == store.wordArt[WordPhotos.key(item,store.interests,store.today)]?.approvedID
        else { return }
        credit = f.credit
      }
  }
}
