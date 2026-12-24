import AVFoundation
import SwiftUI

struct Settings: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @EnvironmentObject var audio: Speaker
  @State var language = Preferences.current.string(forKey: "language") ?? "en"
  @State var accent = Preferences.current.string(forKey: "accent") ?? "en-US"
  @State var voiceID = Preferences.current.string(forKey: "voiceID") ?? ""
  @AppStorage("autoQueueLookups", store: Preferences.current) private var autoQueue = false
  @State var dailyList = ""
  @State private var advanceTranslations = Preferences.current.object(forKey: Store.translationSetting) as? Bool ?? true
  @State var removals = Set<String>()
  @State private var voices = [AVSpeechSynthesisVoice]()
  @State var plan = Plan()
  @State var dateMode = false
  @State var dailyText = ""
  @State var reviewText = ""
  @State var totalText = ""
  @State var endDate = Date()
  @State var importing = false
  @State var openingRevision: Int?
  @State var deep = ""
  @State var exa = ""
  @State var hasDeep = false
  @State var hasExa = false
  @State var library = ""
  @State var hasLibrary = false
  func refresh() {
    hasDeep = !Vault.get("DeepSeek").isEmpty
    hasExa = !Vault.get("Exa").isEmpty
    hasLibrary = ExampleLibrary.configured
  }
  func keyRow(_ name: String, _ key: Binding<String>, _ exists: Bool) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(
        name + "   " + (exists ? tr("Configured", "已配置") : tr("Not set", "未配置")),
        systemImage: exists ? "checkmark.circle" : "key"
      ).font(.subheadline.weight(.medium))
      SecureField(
        exists ? tr("Enter a new key to replace", "输入新密钥以替换") : tr("API key", "接口密钥"), text: key
      ).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(
        removals.contains(name))
      if exists {
        Button(
          removals.contains(name) ? tr("Keep key", "保留密钥") : tr("Remove on save", "保存时移除密钥"),
          role: .destructive
        ) {
          if !removals.insert(name).inserted { removals.remove(name) }
          key.wrappedValue = ""
        }.buttonStyle(.borderless)
      }
    }
  }
  var body: some View {
    NavigationStack {
      Form {
        Section {
          NavigationLink {
            SyncPanel(sync:s.drive)
          } label: {
            Label(tr("iCloud Drive & progress","iCloud 云盘与学习进度"),systemImage:"icloud")
          }.accessibilityIdentifier("progress-sync")
        }.listRowBackground(Color.sheet)
        Section {
          NavigationLink {
            LearningProfile(plan: $plan)
          } label: {
            HStack(spacing: 12) {
              Image(systemName: "person.fill").font(.title3).foregroundStyle(Color.sea)
                .frame(width: 48, height: 48).background(Color.mist, in: Circle())
              VStack(alignment: .leading, spacing: 3) {
                Text(tr("My Profile", "个人资料")).font(.editorial(23, relativeTo: .title3))
                  .foregroundStyle(Color.ink)
                Text(
                  plan.displayedLevel + " · "
                    + (plan.interest.clean.isEmpty
                      ? tr("Choose your interests", "选择感兴趣的话题") : plan.interest)
                ).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
              }
            }.padding(.vertical, 4)
          }.accessibilityIdentifier("profile")
        }.listRowBackground(Color.sheet)
        Section {
          Toggle(tr("Add new lookups to practice", "查到生词时自动加入待练"), isOn: $autoQueue)
        } footer: {
          Text(tr("Includes examples. Automatic additions pause when there is no room today.", "包含例句查词。今日新词名额已满时暂停自动加入。"))
        }
        Section(tr("Preferences", "偏好设置")) {
          Picker(tr("Language", "界面语言"), selection: $language) {
            Text("English").tag("en")
            Text("简体中文").tag("zh")
          }
          Picker(tr("Accent", "朗读口音"), selection: $accent) {
            Text(tr("American", "美式")).tag("en-US")
            Text(tr("British", "英式")).tag("en-GB")
            Text(tr("Australian", "澳式")).tag("en-AU")
          }.onChange(of: accent) { _, _ in
            voiceID = ""
            audio.stop()
          }
          let installed = voices.filter { $0.language == accent }
          Picker(tr("Voice", "朗读声音"), selection: $voiceID) {
            Text(tr("System default", "系统默认")).tag("")
            ForEach(installed, id: \.identifier) { v in
              Text(
                v.name
                  + (v.gender == .male
                    ? tr(" (male)", "（男声）") : v.gender == .female ? tr(" (female)", "（女声）") : "")
              ).tag(v.identifier)
            }
          }
          Button {
            audio.preview(voiceID, accent)
          } label: {
            Label(tr("Preview voice", "试听"), systemImage: "speaker.wave.2")
          }
          Text(
            tr(
              "Only voices installed on this iPhone appear here. Add voices in iOS Accessibility settings.",
              "仅显示本机已有声音。可在 iOS 辅助功能中添加声音。")
          ).font(.footnote).foregroundStyle(.secondary)
        }.listRowBackground(Color.sheet)
        Section(tr("Study plan", "学习计划")) {
          Picker(tr("Daily list", "每日词库"), selection: $dailyList) {
            ForEach(s.listKeys, id: \.self) { key in Text(s.listName(key)).tag(key) }
          }
          Text(
            tr(
              "For You prioritises your goals and interests, then uses other words. Lists share your history.",
              "选「为你推荐」会优先使用目标和兴趣相关的话题，再补充其他新词。各词库共用学习记录。")
          ).font(.footnote).foregroundStyle(.secondary)
          HStack {
            Text(tr("Total words", "总词数"))
            Spacer()
            TextField(tr("Total", "总量"), text: $totalText).accessibilityIdentifier("total-words")
              .keyboardType(
                .numberPad
              ).multilineTextAlignment(.trailing)
          }
          Toggle(tr("Set a deadline", "设置截止日期"), isOn: $dateMode)
          if dateMode {
            DatePicker(
              tr("Finish by", "截止日期"), selection: $endDate,
              in: Day.calendar.startOfDay(for: Date())..., displayedComponents: .date)
          } else {
            HStack {
              Text(tr("New words per day", "每日新词"))
              Spacer()
              TextField(tr("Daily", "每天"), text: $dailyText).accessibilityIdentifier("daily-words")
                .keyboardType(
                  .numberPad
                ).multilineTextAlignment(.trailing)
            }
          }
          HStack {
            Text(tr("Daily review limit", "每日复习上限"))
            Spacer()
            TextField(tr("Reviews", "复习"), text: $reviewText)
              .accessibilityIdentifier("daily-reviews").keyboardType(.numberPad)
              .multilineTextAlignment(.trailing)
          }
          Text(tr("Reviews never reduce your new words. Extra reviews carry over. Set 0 to pause reviews.",
            "复习不占新词名额，超过上限的复习顺延。填 0 可暂停复习。"))
            .font(.caption)
        }.listRowBackground(Color.sheet)
        Section {
          Toggle(tr("Prepare three days of translations", "提前准备三天的译文"), isOn: $advanceTranslations)
            .accessibilityIdentifier("prepare-translations")
          if advanceTranslations && !s.translationStatus.isEmpty {
            Label(s.translationStatus, systemImage: "text.book.closed")
              .font(.subheadline).foregroundStyle(Color.sea)
              .accessibilityIdentifier("translation-progress")
          }
        } footer: {
          Text(tr("Uses DeepSeek credits for missing definitions and examples, including review words. Only words, definitions and sentences are sent. Translations stay on this device.",
            "按学习计划补齐新词和复习词的中文释义和例句。仅向 DeepSeek 发送单词、释义和例句，使用你的 API 额度。译文保存在本机。"))
        }.listRowBackground(Color.sheet)
        PhotoPreferences()
        Section {
          keyRow("DeepSeek", $deep, hasDeep)
          keyRow("Exa", $exa, hasExa)
          keyRow(ExampleLibrary.credential, $library, hasLibrary)
        } header: {
          Text("Ask")
        } footer: {
          Text(
            tr(
              "Keys stay in this device’s Keychain. DeepSeek receives your request, recent conversation, plan and relevant materials, including up to 10 review words only if you enable review sharing for that request. Advance translations are controlled separately. Three-day photo preparation has separate permission to use vocabulary and examples, without your answers or scores. For current facts and public sources, Ink automatically sends a short public topic from your request to Exa. Daily lessons use your approved topic. Requests use your provider credits. With an ExampleLibrary token, new examples come from the shared example library first. It receives the word, your example topic and your level, and a card’s definition only when you ask for examples. It also receives the dictionary definitions and example sentences on a word’s page that still need Chinese. The sentence you are reading and sentences on your own cards are translated but not kept.",
              "密钥保存在本机钥匙串。DeepSeek 接收问题、近期对话、计划和相关材料（仅在本次主动打开分享时读取最多 10 个复习词）。三天翻译可单独开关。三天备图单独授权使用单词和例句，不发送你的回答和分数。需要核实近况或查找来源时，Ink 自动从本条消息中提取简短的公开话题发给 Exa。每日更新仅使用已授权的话题。调用使用你的服务额度。填写 ExampleLibrary 凭证后，补例句时先向共用例句库取。它只收到单词、例句话题和等级，你主动要例句时才收到词卡释义。打开词条页时，它还会收到页面上缺中文的词典释义和例句；你正在读的句子和你自己词卡上的句子只翻译，不保存。"
            ))
        }.listRowBackground(Color.sheet)
        if s.canImport {
          Button(tr("Import Mac progress", "导入 Mac 进度")) {
            #if DEBUG
              let args = ProcessInfo.processInfo.arguments
              if args.contains("-ui-testing") && args.contains("-sample-migration") {
                // Replace only the system file picker. The import and the settings lifecycle are real.
                var incoming = Archive()
                incoming.revision = 1
                incoming.plan.daily = 37
                do { try s.importStudy(JSONEncoder().encode(incoming)) } catch {
                  s.error = error.localizedDescription
                }
                return
              }
            #endif
            importing = true
          }.accessibilityIdentifier("import-mac")
          Text(
            tr(
              "On your Mac, open Export Progress in the project folder and AirDrop the JSON file to Files on your iPhone. Import replaces your current plan.",
              "在 Mac 工程目录中双击「Export Progress」，通过隔空投送把 JSON 存到 iPhone 的「文件」。导入会替换当前计划。")
          )
          .font(.caption)
        }
        Section {
          NavigationLink(tr("Help", "帮助")) {
            ScrollView {
              Text(
                tr(
                  "New words and reviews have separate daily limits. Reveal an answer, then rate recall. A wrong answer is recorded immediately. Your lowest rating for a skill today sets its next review.\n\nIn Library, tap + to import a JSON list (name and words, each with word, meaning and optional example). For reading or listening, use JSON with title and body, or Markdown starting with # and a title on the first line. Select Listen before importing an audio script.\n\nIn Library, tap a word in a passage to look it up. Bookmark entries or add a note to practise them later. Listen without the transcript and use the numbered buttons to repeat sentences.\n\nAsk the Agent for a lesson or an edit. For current events, turn on Search and enter public keywords. Review all changes before applying. Undo is available until you save new activity.",
                  "每日新词和复习分别计算。展开答案后自评，答错会立即记录。系统按当天同一能力的最低评分安排复习。\n\n点书库右上角的加号可导入词库。JSON 词库包含 name 和 words，每个词包含 word、meaning 和可选的 example。阅读和听力可用包含 title 和 body 的 JSON，或首行以 # 加空格和标题开头的 Markdown。导入听力稿前先选「听力」。\n\n在书库中点击正文里的单词查词。收藏、写笔记后可以从笔记本练习。听力页用序号重听某一句。\n\n让 Agent 创建或修改材料。查时事时打开搜索并填写公开关键词。确认预览后应用，新的学习数据保存前可以撤销。"
                )
              ).lineSpacing(7).padding()
            }.navigationTitle(tr("Guide", "使用说明"))
          }
          NavigationLink(tr("Sources & licences", "来源与许可")) {
            ScrollView {
              Text((try? String(contentsOf: Store.resource("Credits.txt"), encoding: .utf8)) ?? "")
                .font(.footnote).padding()
            }
          }
        }.listRowBackground(Color.sheet)
      }.scrollContentBackground(.hidden).background(Color.paper).scrollDismissesKeyboard(
        .interactively
      ).navigationTitle(tr("Settings", "设置"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "取消")) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(tr("Save", "保存")) {
              guard openingRevision == s.data.revision else {
                dismiss()
                return
              }
              do {
                plan.end = dateMode ? Day.key(endDate) : ""
                plan.total = Int(totalText) ?? 0
                if !dateMode { plan.daily = Int(dailyText) ?? 0 }
                plan.reviewLimit = Int(reviewText) ?? -1
                guard plan.valid else {
                  throw Problem(tr("Check the word counts and goals.", "请检查词数和目标。"))
                }
                if !deep.clean.isEmpty { try Vault.put("DeepSeek", deep) }
                if !exa.clean.isEmpty { try Vault.put("Exa", exa) }
                if !library.clean.isEmpty {
                  guard ExampleLibrary.wellFormed(library.clean) else {
                    throw Problem(tr("The ExampleLibrary token is 64 characters of 0-9 and a-f.", "ExampleLibrary 凭证应为 64 位，由 0-9 和 a-f 组成。"))
                  }
                  try Vault.put(ExampleLibrary.credential, library.clean)
                }
                for name in removals { try Vault.put(name, "") }
                var learning = s.learner
                if dailyList != s.dailySource {
                  learning.source = dailyList
                  learning.blend = nil
                }
                if plan == s.data.plan && learning == s.learner
                  || s.edit({
                    $0.plan = plan
                    $0.learner = learning
                  })
                {
                  if advanceTranslations != s.preparesTranslations || !deep.clean.isEmpty || removals.contains("DeepSeek") {
                    Preferences.current.set(advanceTranslations, forKey: Store.translationSetting)
                    s.prepareTranslations(replace: true)
                  }
                  Preferences.current.set(accent, forKey: "accent")
                  Preferences.current.set(voiceID, forKey: "voiceID")
                  if !deep.clean.isEmpty || !exa.clean.isEmpty || removals.contains("DeepSeek") || removals.contains("Exa") { s.prepareWordPhotos(replace:true) }

                  dismiss()
                  Preferences.current.set(language, forKey: "language")
                }
              } catch { s.error = error.localizedDescription }
            }
          }
        }
        .task {
          // Voice discovery may block while the speech service starts.
          guard voices.isEmpty else { return }
          let available = await Task.detached(priority: .utility) {
            AVSpeechSynthesisVoice.speechVoices()
          }.value
          if !Task.isCancelled { voices = available }
        }
        .onAppear {
          refresh()
          if openingRevision == nil {
            dailyList = s.dailySource
            plan = s.data.plan
            dailyText = String(plan.daily)
            reviewText = String(plan.reviewCap)
            totalText = String(plan.total)
            dateMode = !plan.end.isEmpty
            endDate = max(Date(), Day.date(plan.end) ?? Date())
            openingRevision = s.data.revision
          }
        }
        .onDisappear { audio.stop() }.studyImport($importing)
        .onChange(of: s.data.imported) { _, imported in
          if imported == true { dismiss() }
        }
    }.modifier(ErrorPresenter())
  }
}

struct StudyInterestGrid: View {
  @Binding var value: String
  var large = false
  @Environment(\.dynamicTypeSize) private var type
  var picks: [String] {
    value.components(separatedBy: CharacterSet(charactersIn: ",，、/;；")).map(\.clean).filter {
      !$0.isEmpty
    }
  }
  var body: some View {
    let interests = ["F1", "AI", "Startups", "Product design"]
    let labels = ["Formula 1", "AI", tr("Startups", "创业"), tr("Product design", "产品设计")]
    let count = type.isAccessibilitySize ? 1 : (large || type >= .xxxLarge ? 2 : 4)
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: count), spacing: 12
    ) {
      ForEach(interests.indices, id: \.self) { i in
        let key = interests[i]
        let selected = picks.contains { $0.key == key.key || $0.key == labels[i].key }
        Button {
          value =
            (selected
            ? picks.filter { $0.key != key.key && $0.key != labels[i].key } : picks + [key]).joined(
              separator: ", ")
        } label: {
          VStack(spacing: 7) {
            Color.mist.frame(height: large ? 164 : 86)
              .overlay { PhotoPlate(topic: key, context: "") }
              .overlay(alignment: .topTrailing) {
                if selected {
                  Image(systemName: "checkmark").font(.caption.bold()).frame(width: 25, height: 25)
                    .foregroundStyle(Color.navy).background(Color.leaf, in: Circle()).padding(7)
                }
              }
              .clipShape(RoundedRectangle(cornerRadius: large ? 19 : 14))
              .overlay {
                RoundedRectangle(cornerRadius: large ? 19 : 14).strokeBorder(
                  selected ? Color.sea : Color.clear, lineWidth: 2)
              }
            Text(labels[i]).font(large ? .book(.headline) : .caption.weight(.medium))
              .lineLimit(2).minimumScaleFactor(0.8).foregroundStyle(Color.ink)
              .fixedSize(horizontal: false, vertical: true)
          }
        }.buttonStyle(.plain).accessibilityLabel(labels[i])
          .accessibilityAddTraits(selected ? .isSelected : [])
          .accessibilityIdentifier("topic-" + key)
      }
    }
  }
}
