import CryptoKit
import Foundation

extension Material {
  var readingDuration: String {
    let words = body.split(whereSeparator: \.isWhitespace).count
    let seconds = max(1, Int((Double(words) / 2.5).rounded()))
    if kind == .listening && seconds < 60 {
      return tr("~\(seconds) sec", "约 \(seconds) 秒")
    }
    let minutes = (seconds + 59) / 60
    return tr("~\(minutes) min", "约 \(minutes) 分钟")
  }

  fileprivate var readingFingerprint: Data {
    Data(SHA256.hash(data: Data(body.utf8)))
  }
}

// The archive remains the sole source of marks and submitted answers. Only
// navigation state and the date of a manual mark live in device preferences.
struct ReadingBookmark {
  let sentence: Int
  let paragraph: Int
  let markedOn: String?
}

@MainActor extension Store {
  // The app container's absolute path can change after an update.
  private var readingScope: String {
    let main = URL.applicationSupportDirectory.appendingPathComponent("practice.json")
    return "reading.\(file == main ? "device" : file.path)."
  }

  func readingBookmark(_ item: Material) -> ReadingBookmark? {
    guard item.kind != .word,
      let entry = Preferences.current.dictionary(
        forKey: readingScope + item.kind.rawValue + "." + item.id),
      let sentence = entry["sentence"] as? Int, let paragraph = entry["paragraph"] as? Int,
      sentence >= 0, sentence < item.body.utf8.count, (0...sentence).contains(paragraph),
      entry["body"] as? Data == item.readingFingerprint
    else { return nil }
    return ReadingBookmark(
      sentence: sentence, paragraph: paragraph, markedOn: entry["markedOn"] as? String)
  }

  func rememberReading(_ item: Material, sentence: Int, paragraph: Int, markedOn: String? = nil) {
    guard item.kind != .word, sentence >= 0, sentence < item.body.utf8.count,
      (0...sentence).contains(paragraph)
    else { return }
    let prefs = Preferences.current
    let scope = readingScope + item.kind.rawValue
    let recent = prefs.stringArray(forKey: scope) ?? []
    let existing = readingBookmark(item)
    if recent.first != item.id {
      prefs.set([item.id] + Array(recent.filter { $0 != item.id }.prefix(63)), forKey: scope)
    }
    if existing?.sentence != sentence || existing?.paragraph != paragraph || markedOn != nil {
      var entry: [String: Any] = [
        "sentence": sentence, "paragraph": paragraph, "body": item.readingFingerprint,
      ]
      entry["markedOn"] = markedOn ?? existing?.markedOn
      prefs.set(entry, forKey: scope + "." + item.id)
    }
  }

  func resumeMaterial(_ kind: Kind) -> Material? {
    guard kind != .word else { return nil }
    for id in Preferences.current.stringArray(forKey: readingScope + kind.rawValue) ?? [] {
      if let item = index[id], item.kind == kind, !finishedReading(item),
        readingBookmark(item) != nil
      {
        return item
      }
    }
    return nil
  }

  func finishedReading(_ item: Material) -> Bool {
    guard item.kind != .word else { return false }
    guard let quiz = item.quiz, !quiz.isEmpty else { return data.completed.contains(item.id) }
    let answers = data.answers[item.id] ?? []
    return answers.count == quiz.count
      && zip(quiz, answers).allSatisfy { $0.choices.indices.contains($1) }
  }

  func readingFinishedToday(_ item: Material) -> Bool {
    guard finishedReading(item) else { return false }
    if item.quiz?.isEmpty == false { return data.answerDates?[item.id]?.last == today }
    return readingBookmark(item)?.markedOn == today
  }

  func readingStatus(_ item: Material) -> String {
    let listening = item.kind == .listening
    let status: String
    if data.completed.contains(item.id) {
      status = listening ? tr("Listened", "已听") : tr("Read", "已读")
    } else if let bookmark = readingBookmark(item) {
      status =
        listening
        ? tr("Sentence \(bookmark.sentence + 1)", "第 \(bookmark.sentence + 1) 句")
        : tr("Paragraph \(bookmark.paragraph + 1)", "第 \(bookmark.paragraph + 1) 段")
    } else {
      status = listening ? tr("Not listened", "未听") : tr("Unread", "未读")
    }
    guard let count = item.quiz?.count, count > 0 else { return status }
    let answered = data.answers[item.id]?.count ?? 0
    return status + "  ·  " + tr("Quiz \(answered)/\(count)", "已答 \(answered)/\(count)")
  }

  @discardableResult func markReading(_ item: Material) -> Bool {
    guard item.kind != .word, index[item.id] == item, !data.completed.contains(item.id),
      edit({ $0.completed.insert(item.id) })
    else { return false }
    let point = readingBookmark(item)
    rememberReading(
      item, sentence: point?.sentence ?? 0, paragraph: point?.paragraph ?? 0, markedOn: today)
    return true
  }

  @discardableResult func answerReading(_ item: Material, question: Int, choice: Int) -> Bool {
    guard item.kind != .word, index[item.id] == item, let quiz = item.quiz,
      quiz.indices.contains(question),
      quiz[question].choices.indices.contains(choice),
      (data.answers[item.id]?.count ?? 0) == question
    else { return false }
    return edit {
      $0.answers[item.id, default: []].append(choice)
      if $0.answerDates == nil { $0.answerDates = [:] }
      $0.answerDates?[item.id, default: []].append(today)
      if $0.exerciseDays == nil { $0.exerciseDays = [:] }
      $0.exerciseDays?[today, default: 0] += 1
    }
  }
}
