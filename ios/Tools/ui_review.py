"""Local XCUITest runner. Expose only the selected offline tests and their public screenshots."""

import html
import json
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

root = Path(__file__).resolve().parents[2]
q = root / "build" / "UITestRuns"
q.mkdir(exist_ok=True, parents=True)
cases = {
    "cards": ("无图词、有图词和释义", "testWordEvidence"),
    "engage": ("例句点词、保存原句和复练", "testLookUpAndSave"),
    "modes": ("四种题型和草稿", "testPracticeTabsAndDrafts"),
    "select": ("听力查词和返回原句", "testSelectInTranscript"),
    "voice": ("先听后看和麦克风不可用", "testVoiceFallback"),
    "round": ("从练习中提问后返回原题", "testInkInRound"),
    "ink": ("Ink 全屏、返回原页和保留草稿", "testInkReturn"),
    "tabs": ("四个入口和临时授权", "testGlobalAgent"),
    "plan": ("时长、词汇比例和每日进度", "testInkEditors"),
    "tools": ("学习 Agent 调整词库、撤销和确认", "testAgentJourney"),
    "journey": ("个人课程全程及次日复测", "both"),
    "guide": ("个人课程、听读、拒绝麦克风和追问", "testCoachJourney"),
    "transfer": ("次日换场景复测和七天报告", "testCoachRecall"),
    "daily": ("新词、评分、回看及当天练习", "testBackAndDailyPractice"),
    "notebook": ("从收藏再次开始练习", "testNotebookRound"),
    "import": ("修改手机计划后导入 Mac 进度", "testImportAfterPlanEdit"),
    "words-menu": ("词库菜单和取消设置", "testWordsMenuAndCancel"),
    "audio": ("播放、暂停调速、恢复和停止", "testPlaybackControls"),
    "read": ("查词、听力理解和逐句跟读", "testWalkthrough"),
    "privacy": ("文章引用和独立提问", "testReferenceDismissal"),
    "form": ("键盘输入与回看", "testPreserveInput"),
    "setup": ("首次启动和切换中文", "testSetupAndLanguage"),
    "photos": ("兴趣选图、课程与听写", "testEditorialTour"),
    "race": ("车手、车队、四篇阅读和图片来源", "testRaceGallery"),
    "profile": ("个人资料、自动搜图开关和兴趣变更", "testProfileAndPhotos"),
    "all": ("运行全套离线界面验收", ""),
}
paths = {}
lock = threading.Lock()
status = "等待选择"


def run(key):
    global status, paths
    name = "run" + str(int(time.time()))
    status = "正在运行 " + cases[key][0]
    result = q / (name + ".xcresult")
    try:
        target = cases[key][1]
        args = (
            ["-only-testing:EnglishUITests/PracticeUI/testCoachJourney", "-only-testing:EnglishUITests/PracticeUI/testCoachRecall"] if target == "both" else
            ["-only-testing:EnglishUITests/PracticeUI/" + target]
            if target
            else [
                "-only-testing:EnglishUITests",
                "-skip-testing:EnglishUITests/PracticeUI/testConversation",
                "-skip-testing:EnglishUITests/PracticeUI/testInkLive",
                "-skip-testing:EnglishUITests/PracticeUI/testInkExample",
                "-skip-testing:EnglishUITests/PracticeUI/testSceneWithDeepSeek",
                "-skip-testing:EnglishUITests/PracticeUI/testLivePhotoJourney",
            ]
        )
        with (q / (name + ".log")).open("w") as log:
            subprocess.run(
                [
                    "xcodebuild",
                    "-project",
                    "ios/EnglishPractice.xcodeproj",
                    "-scheme",
                    "EnglishPractice",
                    "-destination",
                    "platform=iOS Simulator,name=iPhone 17",
                    "-parallel-testing-enabled",
                    "NO",
                    "-derivedDataPath",
                    q / "build",
                    "test",
                    "-resultBundlePath",
                    result,
                ]
                + args,
                cwd=root,
                stdout=log,
                stderr=subprocess.STDOUT,
            )
        summary = json.loads(
            subprocess.check_output(
                [
                    "xcrun",
                    "xcresulttool",
                    "get",
                    "test-results",
                    "summary",
                    "--path",
                    result,
                ]
            )
        )
        att = q / name
        subprocess.run(
            [
                "xcrun",
                "xcresulttool",
                "export",
                "attachments",
                "--path",
                result,
                "--output-path",
                att,
            ],
            check=True,
            stdout=subprocess.DEVNULL,
        )
        if summary["totalTestCount"] == 0:
            raise RuntimeError("No tests ran")
        new = {}
        for test in json.loads((att / "manifest.json").read_text()):
            for a in test["attachments"]:
                label = a["suggestedHumanReadableName"].split("_")[0]
                if label.isalpha() and a["exportedFileName"].endswith("png"):
                    new[label] = att / a["exportedFileName"]
        paths = new
        status = (
            name
            + " 通过 "
            + str(summary["passedTests"])
            + " 失败 "
            + str(summary["failedTests"])
            + " 跳过 "
            + str(summary["skippedTests"])
        )
    except Exception:
        status = "执行失败 " + name
    finally:
        lock.release()


class Server(BaseHTTPRequestHandler):
    def do_POST(self):
        key = self.path[1:]
        if (
            key not in cases
            or self.headers.get("Origin") != "http://127.0.0.1:49381"
            or self.headers.get("Host") != "127.0.0.1:49381"
        ):
            return self.send_error(403)
        global status
        if lock.acquire(False):
            status = "正在运行 " + cases[key][0]
            threading.Thread(target=run, args=(key,)).start()
        self.send_response(303)
        self.send_header("Location", "/")
        self.end_headers()

    def do_GET(self):
        if self.headers.get("Host") != "127.0.0.1:49381":
            return self.send_error(403)
        p = self.path[1:]
        if p and p not in paths:
            return self.send_error(404)
        self.send_response(200)
        self.send_header("Cache-Control", "no-store")
        self.send_header(
            "Content-type", "image/png" if p else "text/html;charset=utf-8"
        )
        self.end_headers()
        if p:
            return self.wfile.write(paths[p].read_bytes())
        data = "<title>英语练习验收</title><style>body{font:17px system-ui;color:#143d52;background:#f7f5ef;margin:28px}form{display:inline}button{font:inherit;border:0;border-radius:10px;margin:4px;padding:12px;background:#cae19d}img{height:480px}figure{display:inline-grid;margin:8px}</style><h2>English Practice / iPhone 17</h2><p>真实模拟器 XCUITest，使用隔离的学习记录。不会调用付费服务。</p>"
        for k, v in cases.items():
            data += f'<form action="/{k}" method="post"><button>{v[0]}</button></form>'
        data += "<h3>" + html.escape(status) + '</h3><a href="/">刷新结果</a><br>'
        for k in () if lock.locked() else paths:
            data += f'<figure><img src="/{k}"><figcaption>{k}</figcaption></figure>'
        self.wfile.write(data.encode())


if __name__ == "__main__":
    print("http://127.0.0.1:49381/", flush=True)
    ThreadingHTTPServer(("127.0.0.1", 49381), Server).serve_forever()
