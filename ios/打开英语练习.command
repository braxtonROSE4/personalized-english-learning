#!/bin/zsh
set -eu
cd "${0:A:h}"
if [[ ! -f Generated/library.json || ! -f Generated/dictionary.sqlite ]]; then
  python3 -B Tools/prepare.py
fi
device="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
phones=[d for pool in json.load(sys.stdin)["devices"].values() for d in pool if d["name"].startswith("iPhone")]
phones.sort(key=lambda d:(d["name"]!="iPhone 17",d["state"]!="Booted"))
print(phones[0]["udid"] if phones else "")')"
if [[ -z "$device" ]]; then
  echo '请先在 Xcode 安装 iOS 模拟器。'
  exit 1
fi
xcrun simctl bootstatus "$device" -b
devdir="$(xcode-select -p)"
if [[ -d "$devdir/../Applications/DeviceHub.app" ]]; then
  open "devices://device/open?id=$device" || open "$devdir/../Applications/DeviceHub.app"
elif [[ -d "$devdir/Applications/Simulator.app" ]]; then
  open "$devdir/Applications/Simulator.app" --args -CurrentDeviceUDID "$device"
fi
xcodebuild -quiet -project EnglishPractice.xcodeproj -scheme EnglishPractice -configuration Debug -destination "platform=iOS Simulator,id=$device" -derivedDataPath ../build/preview build
xcrun simctl install "$device" ../build/preview/Build/Products/Debug-iphonesimulator/EnglishPractice.app
xcrun simctl launch --terminate-running-process "$device" com.sikaili.englishpractice
