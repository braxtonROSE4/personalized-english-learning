"""Check the iOS development map against Swift, XCTest and the Xcode build phases."""

import json
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

from verify import IOS, SUITES, methods

DOCS = IOS / "Docs/Engineering"
HEADINGS = ("从哪里进入", "代码如何分工", "怎么验证", "容易出错的地方")


def target_sources():
    project = IOS / "EnglishPractice.xcodeproj/project.pbxproj"
    data = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", project]))
    objects = data["objects"]
    paths = {}

    def visit(key, directory):
        obj = objects[key]
        path = directory / obj.get("path", "")
        if obj["isa"] == "PBXFileReference":
            paths[key] = path.as_posix()
        for child in obj.get("children", []):
            visit(child, path)

    visit(objects[data["rootObject"]]["mainGroup"], Path())
    return {
        target["name"]: Counter(
            paths[objects[build]["fileRef"]]
            for phase in target["buildPhases"]
            if objects[phase]["isa"] == "PBXSourcesBuildPhase"
            for build in objects[phase]["files"]
            if paths[objects[build]["fileRef"]].endswith(".swift")
        )
        for target in objects.values()
        if target["isa"] == "PBXNativeTarget"
    }


def main():
    errors = []
    sources = {p.relative_to(IOS).as_posix(): p.read_text() for p in (IOS / "App").rglob("*.swift")}
    compiled = target_sources()
    targets = {"App": "EnglishPractice", **SUITES}
    for folder, target in targets.items():
        disk = Counter(p.relative_to(IOS).as_posix() for p in (IOS / folder).rglob("*.swift"))
        build = compiled.get(target, Counter())
        if not disk or disk != build:
            errors.append(
                f"{target}: disk only {disk - build}, project only {build - disk}. "
                "Check project.yml and run xcodegen generate."
            )
        for path in sorted(disk):
            lines = len((IOS / path).read_text().splitlines())
            if lines > 1000:
                print(
                    f"Warning: {path} has {lines} lines. Split by responsibility before adding features."
                )

    ids = set(
        re.findall(r'\.accessibilityIdentifier\(\s*"([^"]+)"\s*\)', "\n".join(sources.values()))
    )
    tests = methods()
    owners = {}
    selected = set()
    index = (DOCS / "README.md").read_text()
    maps = {p.name: p for p in (DOCS / "feature-map").glob("*.md")}
    links = re.findall(r"\]\(feature-map/([^)]+\.md)\)", index)
    if not maps or Counter(links) != Counter(maps.keys()):
        errors.append("List each feature-map page exactly once in Docs/Engineering/README.md.")
    for name, page in sorted(maps.items()):
        text = page.read_text()
        for heading in HEADINGS:
            if f"## {heading}\n" not in text:
                errors.append(f"{name}: restore the '{heading}' section.")
        rows = re.findall(r"^\| `(App/[^\x60\n]+\.swift)` \| `(\w+)` \|", text, re.MULTILINE)
        index_row = next(
            (line for line in index.splitlines() if f"](feature-map/{name})" in line), ""
        )
        if not rows or {p[4:] for p, _ in rows} != set(re.findall(r"`([^`]+\.swift)`", index_row)):
            errors.append(f"{name}: match the source table to the file list in README.md.")
        for path, symbol in rows:
            if path in owners:
                errors.append(f"{path}: choose one owner between {owners[path]} and {name}.")
            owners[path] = name
            if path not in sources:
                errors.append(f"{name}: update missing file {path}.")
            elif not re.search(
                rf"\b(?:func|actor|class|struct|enum|protocol|extension)\s+{symbol}\b",
                sources[path],
            ):
                errors.append(f"{name}: update symbol {symbol} in {path}.")
        identifiers = re.findall(r"^界面标识 (.+)$", text, re.MULTILINE)
        listed = set(re.findall(r"`([^`]+)`", " ".join(identifiers)))
        if not listed or listed - ids:
            errors.append(f"{name}: check static accessibility identifiers {sorted(listed - ids)}.")
        commands = re.findall(r"^python3 -B Tools/verify\.py (.+)$", text, re.MULTILINE)
        names = set(" ".join(commands).split())
        if not names or names - tests.keys():
            errors.append(f"{name}: check XCTest names {sorted(names - tests.keys())}.")
        selected.update(names)
    for missing in sorted(sources.keys() - owners.keys()):
        errors.append(f"{missing}: assign a primary feature map and update the index.")
    for error in errors:
        print(error, file=sys.stderr)
    if errors:
        return 1
    print(
        f"OK: {len(maps)} maps, {len(sources)} app sources, {len(selected)} named tests, "
        f"{len(targets)} Xcode targets. No tests executed."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
