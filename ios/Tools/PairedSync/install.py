"""Install the local background job after a successful first transfer."""

import json
import os
import plistlib
import shutil
import subprocess
from pathlib import Path

from sync import RES, ROOT, STATE, write

os.umask(0o077)
label = "com.sikaili.englishpractice.paired"
dest = Path.home() / "Library/LaunchAgents" / (label + ".plist")
node = shutil.which("node")
if not node or not (STATE / "current.json").exists():
    raise SystemExit("Verify the initial transfer first. Node must be available.")
device = json.loads((STATE / "config.json").read_text())["device"]
domain = "gui/" + str(os.getuid())
if dest.exists():
    old = plistlib.loads(dest.read_bytes())
    if str(STATE / "sync.py") not in old["ProgramArguments"]:
        raise SystemExit("Different job at destination")
    subprocess.run(["launchctl", "bootout", domain + "/" + label], check=False)
for name in ("sync.py", "plan.cjs"):
    shutil.copyfile(ROOT / name, STATE / name)
write(STATE / "config.json", {"device": device, "node": node})
plist = {
    "Label": label,
    "RunAtLoad": True,
    "StartInterval": 60,
    "ProcessType": "Background",
    "LowPriorityIO": True,
    "ProgramArguments": [
        str(RES / "runtime/bin/python3.13"),
        "-IB",
        str(STATE / "sync.py"),
    ],
}
dest.write_bytes(plistlib.dumps(plist))
subprocess.run(["plutil", "-lint", dest], check=True)
subprocess.run(["launchctl", "bootstrap", domain, dest], check=True)
