#!/usr/bin/env bash
# Builds the app and runs the unit + UI test suites on an iPhone simulator.
# Usage: scripts/test-ios.sh            (from the repository root, on a Mac with Xcode)
set -euo pipefail
cd "$(dirname "$0")/.."

# Pick the newest available iPhone simulator.
DEVICE_ID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
best=None
for runtime,devs in d.items():
    if "iOS" not in runtime: continue
    ver=tuple(int(x) for x in runtime.split("iOS-")[-1].split("-"))
    for dev in devs:
        if dev["name"].startswith("iPhone") and (best is None or ver>best[0]):
            best=(ver,dev["udid"],dev["name"])
print(best[1] if best else "")
')
if [ -z "$DEVICE_ID" ]; then echo "No iPhone simulator found. Install one in Xcode > Settings > Platforms." >&2; exit 1; fi
echo "Using simulator $DEVICE_ID"

mkdir -p build && rm -rf build/TestResults.xcresult
xcodebuild test \
  -project ShopTimeBid.xcodeproj \
  -scheme ShopTimeBid \
  -destination "id=$DEVICE_ID" \
  -resultBundlePath build/TestResults.xcresult \
  CODE_SIGNING_ALLOWED=NO \
  | tee build/xcodebuild.log | (command -v xcpretty >/dev/null && xcpretty || cat)
