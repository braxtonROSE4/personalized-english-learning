#!/usr/bin/env python3
"""Place a device token into the installed app on a paired iPhone.

    python3 -B send_token.py <label> [device name or UDID]

The app moves the token into its Keychain at the next launch and removes the file.
The token is never printed.
"""
import json
import pathlib
import subprocess
import sys
import tempfile

BUNDLE = "com.sikaili.englishpractice"
STORE = pathlib.Path.home() / "Library/Application Support/SikaiEnglish/example-library/devices.json"


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    tokens = json.loads(STORE.read_text())
    label = sys.argv[1]
    if label not in tokens:
        sys.exit(f"no token named {label}; create one with provision.py")
    device = sys.argv[2] if len(sys.argv) > 2 else connected()
    with tempfile.TemporaryDirectory() as folder:
        file = pathlib.Path(folder) / "ExampleLibrary.token"
        file.write_text(tokens[label])
        file.chmod(0o600)
        result = subprocess.run(
            ["xcrun", "devicectl", "device", "copy", "to", "--device", device, "--domain-type", "appDataContainer",
             "--domain-identifier", BUNDLE, "--source", str(file),
             "--destination", "Library/Application Support/ExampleLibrary.token"],
            capture_output=True, text=True)
    if result.returncode:
        sys.exit("copy failed: " + (result.stderr.strip().splitlines() or ["unknown error"])[-1])
    print(f"token {label} placed on {device}; open the app once to finish")


def connected():
    with tempfile.NamedTemporaryFile(suffix=".json") as out:
        subprocess.run(["xcrun", "devicectl", "list", "devices", "--json-output", out.name],
                       capture_output=True, check=True)
        devices = json.load(open(out.name))["result"]["devices"]
    ready = [d for d in devices if d.get("connectionProperties", {}).get("pairingState") == "paired"
             and d.get("hardwareProperties", {}).get("platform") == "iOS"
             and d.get("connectionProperties", {}).get("tunnelState") != "unavailable"]
    if len(ready) != 1:
        sys.exit(f"{len(ready)} iPhones are reachable; name one as the second argument")
    return ready[0]["hardwareProperties"]["udid"]


if __name__ == "__main__":
    main()
