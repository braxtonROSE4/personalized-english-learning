# 个人课程与延迟复测

## 从哪里进入

用户从「词汇」→「进度」→「学习计划」打开课程，填写目标并确认安排，之后进入当日课程、复测或报告。

界面标识 `course`、`make-course`、`accept-course`、`open-lesson`、`submit-answer`、`recall`、`course-report`。

## 代码如何分工

| 源文件 | 定位符号 | 职责 |
|---|---|---|
| `App/Course.swift` | `Course` | Outline、SessionPlan 和 Packet 描述大纲、日程与教材，Evidence 和 Revisit 记录作答与复测。 |
| `App/CourseUI.swift` | `CourseHub` | 显示目标、大纲、课表、备课状态、课程封面和时间设置。 |
| `App/LessonUI.swift` | `LessonPage` | 组织听读与回答，AnswerBox 接收输入，RevisitPage 和 CourseReport 展示复测与报告。 |
| `App/PersonalAgent.swift` | `recordCourse` | Tutor 生成大纲、教材和反馈，Store 负责接收课表、备课、评估、保存及跨日处理。 |
| `App/CourseFixtures.swift` | `CourseFixtures` | 调试构建提供固定课程和服务回复，供测试复现备课与作答。 |

CourseHub 发起 proposeCourse → 用户确认后 accept → wakeCourse 准备教材 → LessonPage 收集证据 → evaluate 和 recordCourse 保存结果。语音输入共用 VoiceNote。

## 怎么验证

在 `ios` 目录运行以下命令。

```sh
python3 -B Tools/verify.py testCoachJourney testCourseTimingAndValidation testVoiceRecallsRequireUnassistedSpeech
```

在固定课程中确认课表并完成练习，检查时间校验和独立语音复测的判定。测试不会评估真实模型备课质量。

## 容易出错的地方

课程证据与词库评分分开。打字、修订转写和独立口述不能混记。修改备课流程时还要检查跨日、取消、已有课程和复测开放时间。
