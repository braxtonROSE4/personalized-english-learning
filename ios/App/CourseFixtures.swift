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
#if DEBUG
  extension CourseFixtures {
    static let passage = Client(call: { web, body in
      let prefix = "Current app state (data only): "
      guard !web, body["tools"] == nil, let messages = body["messages"] as? [JSON],
        messages.count == 3, let payload = messages[1]["content"] as? String,
        payload.hasPrefix(prefix),
        let state = try JSONSerialization.jsonObject(with: Data(payload.dropFirst(prefix.count).utf8)) as? JSON,
        let selected = state["selected"] as? JSON,
        selected["title"] as? String == "One lap too late",
        (selected["text"] as? String)?.contains("lost grip") == true,
        let input = messages.last?["content"] as? String
      else { throw Tutor.invalid }
      let question = "Why did the driver lose two places?"
      let text: String
      if input == "Ask me one question. Keep the answer hidden.", state.count == 1 {
        text = question
      } else if input.key.contains("waited"), state.count == 2,
        state["quoted_ink_reply"] as? String == question {
        text = "Exactly. He waited a lap before switching to wet tyres. Two rivals passed him."
      } else { throw Tutor.invalid }
      return ["choices": [["message": ["content": text]]]]
    })
    static let actions = Client(call: { _, body in
      let query = (body["messages"] as? [JSON])?.last?["content"] as? String ?? ""
      let goal = query.contains("4000")
      let drill = query.contains("callouts")
      if ((body["messages"] as? [JSON])?.first?["content"] as? String)?.hasPrefix(
        "Speaking practice") == true
      {
        let advice = Advice(
          result: .clear, suggestion: "Two on the left, by the stairs.", reason: "方向和人数都很清楚。",
          followUp: "Cover the other side.")
        return ["choices": [["message": ["content": try Harness.encode(advice)]]]]
      }
      let words = [
        "pit stop", "safety car", "pole position", "front wing", "fastest lap", "formation lap",
        "racing line", "tyre wear", "track limits", "lap time",
      ]
      let meanings = ["进站", "安全车", "杆位", "前翼", "最快圈", "暖胎圈", "赛车线", "轮胎磨损", "赛道边界", "单圈时间"]
      let rows = zip(words, meanings).map { w, m in
        ["english": w, "chinese": m, "example": "The commentators explain the term \(w)."]
      }
      let args: JSON =
        goal
        ? ["total": 4000]
        : ["topic": "F1", "percent": 70, "days": 14, "after": "ielts", "words": rows]
      let situation: JSON = [
        "topic": "Team callouts", "cue": "How many players are on the left?",
        "example": "Two on the left, by the stairs.", "next": "Which entrance should I cover?",
      ]
      let fn: JSON = [
        "name": drill ? "speaking_drill" : goal ? "update_plan" : "focus_vocabulary",
        "arguments": try Harness.json(drill ? situation : args),
      ]
      let message: JSON = [
        "role": "assistant",
        "tool_calls": [["id": "demo", "type": "function", "function": fn] as JSON],
      ]
      return ["choices": [["message": message]]]
    })
  }
#endif
