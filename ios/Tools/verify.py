"""Run named XCTest methods in a disposable simulator. Keep the log and screenshots."""

import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

IOS = Path(__file__).resolve().parents[1]
SUITES = {"Tests": "EnglishTests", "UITests": "EnglishUITests"}


def methods():
    result = {}
    for folder, target in SUITES.items():
        for source in (IOS / folder).rglob("*.swift"):
            # This project also declares tests in extensions of the XCTestCase.
            suite = None
            for line in source.read_text().splitlines():
                owner = re.match(
                    r"^(?:@MainActor\s+)?(?:final class|class|extension)\s+(\w+)", line
                )
                if owner:
                    suite = owner[1]
                method = re.match(r"^\s*(?:@MainActor\s+)?func (test\w+)\s*\(", line)
                if not method or not suite:
                    continue
                name = method[1]
                if name in result:
                    raise ValueError(f"Duplicate XCTest method {name}. Use distinct names.")
                result[name] = f"{target}/{suite}/{name}"
    return result


def source_hashes():
    paths = [IOS / "project.yml", IOS / "EnglishPractice.xcodeproj/project.pbxproj"]
    for folder in ("App", *SUITES):
        paths.extend(sorted((IOS / folder).rglob("*.swift")))
    return {
        str(path.relative_to(IOS)): hashlib.sha256(path.read_bytes()).hexdigest() for path in paths
    }


def run(names):
    tests = methods()
    unknown = set(names) - tests.keys()
    if unknown:
        raise SystemExit("Unknown XCTest methods: " + ", ".join(sorted(unknown)))
    for filename in ("library.json", "dictionary.sqlite", "word_details.sqlite"):
        if not (IOS / "Generated" / filename).is_file():
            raise SystemExit("Missing resources. Run python3 -B Tools/prepare.py from ios.")
    # Never opt into provider calls or private corpus replays via inherited settings.
    env = {
        k: v for k, v in os.environ.items() if not k.startswith(("RUN_", "INK_", "TEST_RUNNER_"))
    }
    builds = IOS.parent / "build" / "FeatureChecks"
    builds.mkdir(parents=True, exist_ok=True)
    output = Path(tempfile.mkdtemp(dir=builds))
    result = output / "tests.xcresult"
    print(f"Evidence: {output}", flush=True)
    before = source_hashes()
    manifest = {"tests": [tests[name] for name in names], "sources": before}
    (output / "inputs.json").write_text(json.dumps(manifest, indent=2))
    sim = ["xcrun", "simctl"]
    device = subprocess.check_output(
        [*sim, "create", "EnglishPractice-" + output.name, "iPhone 17"], text=True
    ).strip()
    print(f"Simulator: {device}", flush=True)
    try:
        with tempfile.TemporaryDirectory(prefix="EnglishPractice-") as derived:
            command = [
                "xcodebuild",
                "test",
                "-project",
                "EnglishPractice.xcodeproj",
                "-scheme",
                "EnglishPractice",
                "-destination",
                f"id={device}",
                "-derivedDataPath",
                derived,
                "-parallel-testing-enabled",
                "NO",
                "-resultBundlePath",
                str(result),
                *["-only-testing:" + tests[name] for name in names],
            ]
            with (output / "build.log").open("w") as log:
                status = subprocess.run(
                    command, cwd=IOS, env=env, check=False, stdout=log, stderr=subprocess.STDOUT
                )
            after = source_hashes()
            changed = sorted(
                k for k in before.keys() | after.keys() if before.get(k) != after.get(k)
            )
            if changed:
                print(
                    "Warning: these files changed during testing. Results apply to the tested build only:",
                    *changed,
                )
                (output / "changed.txt").write_text("\n".join(changed) + "\n")
            if not result.exists():
                raise SystemExit("No test bundle. Inspect build.log.")
            summary = subprocess.check_output(
                ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", result]
            )
            (output / "summary.json").write_bytes(summary)
            counts = json.loads(summary)
            print(
                {k: counts.get(k) for k in ("result", "passedTests", "failedTests", "skippedTests")}
            )
            if (
                status.returncode
                or counts.get("result") != "Passed"
                or counts.get("passedTests") != len(names)
                or counts.get("totalTestCount") != len(names)
            ):
                raise SystemExit(
                    "Some tests failed, were skipped or did not run. Inspect tests.xcresult."
                )
    finally:
        subprocess.run([*sim, "delete", device], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tests", nargs="+", help="XCTest method names, e.g. testGlobalAgent")
    run(list(dict.fromkeys(parser.parse_args().tests)))
