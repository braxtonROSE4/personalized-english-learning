#if DEBUG
  import Foundation

  enum CourseFixtures {
    static let plan = Outline(
      goal: "Introduce a product to developers", audience: "A developer at a demo",
      success: "Explain a benefit and give an example.", interest: "Motor racing", minutes: 20,
      weekdays: [1, 2, 3, 4, 5, 6, 7], units: ["Describe the problem", "Answer a tough question"])
    static let lesson = Packet(
      title: "A faster pit stop",
      terms: [
        Expression(english: "save time", chinese: "节省时间"),
        Expression(english: "pit crew", chinese: "维修团队"),
      ],
      listen: CourseQuiz(
        text: "Why does the pit crew use a timer? They want to save time during each stop.",
        question: "Why use a timer?",
        choices: ["To save time", "To hire a driver", "To weigh the car"], answer: 0,
        quote: "They want to save time during each stop."),
      read: CourseQuiz(
        text:
          "Our pit crew used to write every change on paper. To save time, they built a simple app. Now the whole team sees an update as soon as a wheel is changed.",
        question: "What did the team use before the app?",
        choices: ["A radio", "Paper", "A whiteboard"], answer: 1,
        quote: "Our pit crew used to write every change on paper."),
      prompt: "Tell a developer how the app helps the team.",
      hints: ["time", "The app helps us…", "We save time by sharing each update instantly."],
      transfer: "A friend spends hours planning meals. How would a shared shopping list help?")
    static let client = Client(call: { exa, body in
      guard !exa, let messages = body["messages"] as? [JSON],
        let task = messages[0]["content"] as? String, let data = messages[1]["content"] as? String
      else { throw Tutor.invalid }
      let text: String
      if task.hasPrefix("Outline") {
        text = "{\"plan\":" + (try Harness.encode(plan)) + "}"
      } else if task.hasPrefix("Lesson") {
        text = try Harness.encode(lesson)
      } else {
        let first = data.contains("\"first\"")
        text = try Harness.encode(
          Advice(
            result: first ? .grammar : .clear,
            suggestion: first ? "It saves time for the crew." : "The list makes shopping faster.",
            reason: first ? "主语是 it，动词要用 saves。" : "表达清楚，意思准确。",
            followUp: first
              ? "Which update would save the crew the most time?"
              : "What else would make a weekly shop easier?"))
      }
      return ["choices": [["message": ["content": text]]]]
    })
    static func yesterday(_ date: String) -> Course {
      let day = Day.add(date, -1)
      var c = Course(plan: plan, sessions: plan.calendar(from: day))
      let e = Evidence(
        lesson: c.sessions[0].id, date: day, at: Day.date(day)!, kind: .first, mode: .typed,
        hint: 0, question: lesson.prompt, answer: "It save time.", phrase: lesson.phrase,
        advice: Advice(
          result: .grammar, suggestion: "It saves time.", reason: "使用第三人称单数。",
          followUp: "Which update helps?"), correct: false)
      c.sessions[0].packet = lesson
      c.sessions[0].finished = day
      c.sessions[0].step = 5
      c.evidence = [e]
      c.enqueue(e, day, Day.date(day)!)
      c.auto = false
      return c
    }
  }
#endif
