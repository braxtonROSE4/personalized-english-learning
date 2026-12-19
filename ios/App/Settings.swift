import AVFoundation
import SwiftUI

struct Settings: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @EnvironmentObject var audio: Speaker
  @State var language = Preferences.current.string(forKey: "language") ?? "en"
  @State var accent = Preferences.current.string(forKey: "accent") ?? "en-US"
  @State var voiceID = Preferences.current.string(forKey: "voiceID") ?? ""
  @State var dailyList = ""
  @State var removals = Set<String>()
  @State var voices = AVSpeechSynthesisVoice.speechVoices()
  @State var plan = Plan()
  @State var dateMode = false
  @State var dailyText = ""
  @State var totalText = ""
  @State var endDate = Date()
  @State var importing = false
  @State var openingRevision: Int?
  @State var deep = ""
  @State var exa = ""
  @State var hasDeep = false
  @State var hasExa = false
  func refresh() {
    hasDeep = !Vault.get("DeepSeek").isEmpty
    hasExa = !Vault.get("Exa").isEmpty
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
        }
        Section(tr("Study plan", "学习计划")) {
          Picker(tr("Daily list", "每日词库"), selection: $dailyList) {
            ForEach(s.listKeys, id: \.self) { key in Text(s.listName(key)).tag(key) }
          }
          Text(
            tr(
              "My interests prioritises matching topics, then uses other words. Lists share your history.",
              "选「我的兴趣」会先学相关话题，再补充其他新词。各词库共用学习记录。")
          ).font(.footnote).foregroundStyle(.secondary)
          TextField(
            tr("Goal, e.g. explain my product", "学习目标，比如介绍自己的产品"), text: $plan.goal, axis: .vertical
          )
          TextField(tr("Interests", "兴趣话题"), text: $plan.interest, axis: .vertical)
          Picker(tr("Level", "水平"), selection: $plan.level) {
            ForEach(["A1", "A2", "B1", "B2", "C1", "C2"], id: \.self) { Text($0).tag($0) }
          }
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
              Text(tr("New words per day", "每天新词数"))
              Spacer()
              TextField(tr("Daily", "每天"), text: $dailyText).accessibilityIdentifier("daily-words")
                .keyboardType(
                  .numberPad
                ).multilineTextAlignment(.trailing)
            }
          }
          Text(tr("Choose 1 to 20,000 words. Reviews are separate.", "可设 1 至 20000 个词，复习单独计算。"))
            .font(.caption)
        }
        Section {
          keyRow("DeepSeek", $deep, hasDeep)
          keyRow("Exa", $exa, hasExa)
        } header: {
          Text("Agent")
        } footer: {
          Text(
            tr(
              "Keys stay in this device’s Keychain. DeepSeek receives your request, recent conversation, plan and relevant materials, including up to 10 review words only if you enable review sharing for that request. Exa receives a public topic from this message or your keywords when Search is on, or the topic you approved for daily lessons. Requests use your provider credits.",
              "密钥保存在本机钥匙串。DeepSeek 接收问题、近期对话、计划和相关材料（仅在本次主动打开分享时读取最多 10 个复习词）。Exa 在开启搜索时接收本次话题或指定关键词，也会接收已授权每日更新的话题。调用使用你的服务额度。"
            ))
        }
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
                  "Start with due reviews. Reveal an answer, then rate recall. A wrong answer is recorded immediately. Your lowest rating for a skill today sets its next review.\n\nIn Library, tap + to import a JSON list (name and words, each with word, meaning and optional example). For reading or listening, use JSON with title and body, or Markdown starting with # and a title on the first line. Select Listen before importing an audio script.\n\nIn Library, tap a word in a passage to look it up. Bookmark entries or add a note to practise them later. Listen without the transcript and use the numbered buttons to repeat sentences.\n\nAsk the Agent for a lesson or an edit. For current events, turn on Search and enter public keywords. Review all changes before applying. Undo is available until you save new activity.",
                  "先完成到期复习。展开答案后自评，答错会立即记录。系统按当天同一能力的最低评分安排复习。\n\n点书库右上角的加号可导入词库。JSON 词库包含 name 和 words，每个词包含 word、meaning 和可选的 example。阅读和听力可用包含 title 和 body 的 JSON，或首行以 # 加空格和标题开头的 Markdown。导入听力稿前先选「听力」。\n\n在书库中点击正文里的单词查词。收藏、写笔记后可以从笔记本练习。听力页用序号重听某一句。\n\n让 Agent 创建或修改材料。查时事时打开搜索并填写公开关键词。确认预览后应用，新的学习数据保存前可以撤销。"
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
        }
      }.scrollDismissesKeyboard(.interactively).navigationTitle(tr("Settings", "设置"))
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
                guard plan.valid else {
                  throw Problem(tr("Check the word counts and goals.", "请检查词数和目标。"))
                }
                if !deep.clean.isEmpty { try Vault.put("DeepSeek", deep) }
                if !exa.clean.isEmpty { try Vault.put("Exa", exa) }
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
                  Preferences.current.set(accent, forKey: "accent")
                  Preferences.current.set(voiceID, forKey: "voiceID")

                  dismiss()
                  Preferences.current.set(language, forKey: "language")
                }
              } catch { s.error = error.localizedDescription }
            }
          }
        }
        .onAppear {
          refresh()
          if openingRevision == nil {
            dailyList = s.dailySource
            plan = s.data.plan
            dailyText = String(plan.daily)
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
