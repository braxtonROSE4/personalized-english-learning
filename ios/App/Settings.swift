import SwiftUI

struct Settings: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @AppStorage("language") var language = "en"
  @AppStorage("accent") var accent = "en-US"
  @State var plan = Plan()
  @State var dateMode = false
  @State var endDate = Date()
  @State var importing = false
  @State var configured = false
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
        name + " · " + (exists ? tr("Configured", "已配置") : tr("Not set", "未配置")),
        systemImage: exists ? "checkmark.circle" : "key"
      ).font(.subheadline.weight(.medium))
      SecureField(
        exists ? tr("Enter a new key to replace", "输入新密钥以替换") : tr("API key", "接口密钥"), text: key
      ).textInputAutocapitalization(.never).autocorrectionDisabled()
      if exists {
        Button(tr("Remove key", "移除密钥"), role: .destructive) {
          do {
            try Vault.put(name, "")
            refresh()
          } catch { s.error = error.localizedDescription }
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
          Picker(tr("Voice", "朗读口音"), selection: $accent) {
            Text(tr("American", "美式")).tag("en-US")
            Text(tr("British", "英式")).tag("en-GB")
            Text(tr("Australian", "澳式")).tag("en-AU")
          }
        }
        Section(tr("Study plan", "学习计划")) {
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
            TextField("", value: $plan.total, format: .number.grouping(.never)).keyboardType(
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
              TextField("", value: $plan.daily, format: .number.grouping(.never)).keyboardType(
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
              "Keys stay in this device’s Keychain. DeepSeek receives your request, recent conversation, plan and relevant materials, including up to 10 review words on request. Exa receives only a topic from the current message or keywords you specify when Search is on. Requests use your provider credits.",
              "密钥保存在本机钥匙串。DeepSeek 接收问题、近期对话、计划和相关材料（按需读取最多 10 个复习词）。Exa 仅在开启搜索时接收本次话题或指定关键词。调用使用你的服务额度。"
            ))
        }
        if s.data.revision == 0 && s.data.messages.isEmpty {
          Button(tr("Import Mac progress", "导入 Mac 进度")) { importing = true }
        }
        Section {
          NavigationLink(tr("Learning guide", "使用说明")) {
            ScrollView {
              Text(
                tr(
                  "Start with due reviews. Reveal an answer, then rate recall. A wrong answer is recorded immediately. Your lowest rating for a skill today sets its next review.\n\nIn Library, tap a word in a passage to look it up. Bookmark entries or add a note to practise them later. Listen without the transcript and use the numbered buttons to repeat sentences.\n\nAsk the Agent for a lesson or an edit. For current events, turn on Search and enter public keywords. Review all changes before applying. Undo is available until you save new activity.",
                  "先完成到期复习。展开答案后自评，答错会立即记录。系统按当天同一能力的最低评分安排复习。\n\n在书库中点击正文里的单词查词。收藏、写笔记后可以从笔记本练习。听力页用序号重听某一句。\n\n让 Agent 创建或修改材料。查时事时打开搜索并填写公开关键词。确认预览后应用，新的学习数据保存前可以撤销。"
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
              do {
                plan.end = dateMode ? Day.key(endDate) : ""
                guard plan.valid else {
                  throw Problem(tr("Check the word counts and goals.", "请检查词数和目标。"))
                }
                if !deep.clean.isEmpty { try Vault.put("DeepSeek", deep) }
                if !exa.clean.isEmpty { try Vault.put("Exa", exa) }
                if plan == s.data.plan || s.edit({ $0.plan = plan }) { dismiss() }
              } catch { s.error = error.localizedDescription }
            }
          }
        }
        .onAppear {
          refresh()
          if !configured {
            plan = s.data.plan
            dateMode = !plan.end.isEmpty
            endDate = max(Date(), Day.date(plan.end) ?? Date())
            configured = true
          }
        }
        .studyImport($importing).onChange(of: s.data.revision) { _, _ in dismiss() }
    }.modifier(ErrorPresenter())
  }
}
