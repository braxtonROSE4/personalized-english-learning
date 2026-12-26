"""Build a signed, self-contained macOS ZIP without an installed copy of the app."""
import argparse
import hashlib
import os
import platform
import plistlib
import shutil
import subprocess
import tempfile
from pathlib import Path

from chinese_data import restore as restore_chinese
from dictionary_data import index_examples, restore

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
DIST = ROOT / "dist"
VERSION = plistlib.loads((ROOT / "app/macos/Info.plist").read_bytes())["CFBundleShortVersionString"]
PYTHON = {
    "arm64": ("aarch64", "718a87bf84d81cb81355488ca37be1f66c2252304be2090721016948de96e7ca"),
    "x86_64": ("x86_64", "2a84ac3dff6892d857b3bf7fc00f88335ed97f4ac4577e0651a56cc7f13239d7"),
}


def run(*args, **options):
    subprocess.run(args, check=True, **options)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def runtime(arch, work, dest):
    cpu, expected = PYTHON[arch]
    name = f"cpython-3.13.11+20260127-{cpu}-apple-darwin-install_only_stripped.tar.gz"
    url = "https://github.com/astral-sh/python-build-standalone/releases/download/20260127/"
    archive = BUILD / name
    if not archive.exists() or sha256(archive) != expected:
        download = work / name
        run("curl", "-fLsS", "--retry", "3", "--proto", "=https",
            url + name.replace("+", "%2B"), "-o", download)
        if sha256(download) != expected:
            raise ValueError(f"Checksum mismatch for {name}")
        download.replace(archive)
    run("tar", "-xzf", archive, "-C", work)
    src = work / "python"
    (dest / "bin").mkdir(parents=True)
    lib = dest / "lib/python3.13"
    shutil.copytree(src / "lib/python3.13", lib, ignore=shutil.ignore_patterns(
        "config-3.13-darwin", "site-packages", "ensurepip", "idlelib", "tkinter",
        "_tkinter*.so", "__pycache__", "*.pyc"))
    for path in ("bin/python3.13", "lib/libpython3.13.dylib"):
        shutil.copyfile(src / path, dest / path)
    # Standalone CPython uses @rpath. Resolve its build-time sysconfig paths at launch.
    config = lib / "_sysconfigdata__darwin_darwin.py"
    with config.open("a", encoding="utf-8") as f:
        f.write("""
import os as _os
_root = _os.path.dirname(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))))
for _key, _value in build_time_vars.items():
    if isinstance(_value, str):
        build_time_vars[_key] = _value.replace("/install", _root)
""")
    (lib / "EXTERNALLY-MANAGED").write_text(
        "[externally-managed]\nError=This runtime belongs to English Practice.\n")
    for binary in [dest / "bin/python3.13", dest / "lib/libpython3.13.dylib",
                   *lib.glob("lib-dynload/*.so")]:
        binary.chmod(0o755)
        run("lipo", binary, "-verify_arch", arch)
        run("codesign", "--force", "--sign", "-", binary)
        run("codesign", "--verify", "--strict", binary)


def package(arch, work, dictionary):
    print(f"Building {arch}", flush=True)
    work.mkdir()
    package_dir = work / "package"
    app = package_dir / "英语练习.app"
    contents = app / "Contents"
    exe = contents / "MacOS/Practice"
    exe.parent.mkdir(parents=True)
    native = ROOT / "app/macos"
    shutil.copyfile(native / "Info.plist", contents / "Info.plist")
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    run("swiftc", "-O", "-target", f"{arch}-apple-macosx{info['LSMinimumSystemVersion']}",
        "main.swift", "-o", exe, cwd=native)
    run("lipo", exe, "-verify_arch", arch)
    ui = contents / "Resources"
    for path in [ROOT / "app/web", ROOT / "app/service", ROOT / "resources"]:
        shutil.copytree(path, ui, dirs_exist_ok=True, ignore=shutil.ignore_patterns(
            ".*", "__pycache__", "*.pyc", "*.sqlite*", "*.wav", "*.safetensors"))
    shutil.copyfile(native / "main.swift", ui / "main.swift")
    shutil.copyfile(dictionary, ui / "dictionary.sqlite")
    index_examples(dictionary, ui / "example-pool.sqlite")
    restore_chinese(ROOT / "data/chinese-index.jsonl.gz", ui / "chinese.sqlite")
    for name in ("LICENSE", "NOTICE"):
        shutil.copyfile(ROOT / name, ui / name)
    runtime(arch, work, ui / "runtime")
    run("codesign", "--force", "--sign", "-", app)
    run("codesign", "--verify", "--strict", "--deep", app)
    name = f"English-Practice-{VERSION}-macos-{arch}.zip"
    shutil.copyfile(ui / "LICENSE", package_dir / "个人使用许可.txt")
    shutil.copyfile(ui / "NOTICE", package_dir / "NOTICE.txt")
    run("ditto", "-c", "-k", "--norsrc", "--noextattr", package_dir, work / name)
    (work / name).replace(DIST / name)
    return DIST / name


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("arch", choices=[*PYTHON, "all"], nargs="?", default=platform.machine())
    arch = args.parse_args().arch
    BUILD.mkdir(exist_ok=True)
    DIST.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as folder:
        work = Path(folder)
        dictionary = work / "dictionary.sqlite"
        restore(dictionary)
        for cpu in PYTHON if arch == "all" else [arch]:
            print(package(cpu, work / cpu, dictionary))
    sums = []
    for cpu in PYTHON:
        path = DIST / f"English-Practice-{VERSION}-macos-{cpu}.zip"
        if path.exists():
            sums.append(f"{sha256(path)}  {path.name}\n")
    (DIST / "SHA256SUMS.txt").write_text("".join(sums))


if __name__ == "__main__":
    os.umask(0o022)
    main()
