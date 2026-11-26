#!/bin/zsh
# Captures raw App Store screenshots and preview recordings from the iOS Simulator, using the
# app's debug-only demo scenes (App/Demo/DemoMode.swift). Then frames them with make-assets.
#
#   Marketing/capture.sh [outDir]      (default: Marketing/Output)
#
# Needs an installed iOS Simulator runtime (Xcode > Settings > Components).
set -euo pipefail

ROOT=${0:A:h:h}
OUT=${1:-$ROOT/Marketing/Output}
RAW=$OUT/raw
BUNDLE=com.nedelva.FiveInLine
DERIVED=$OUT/.build-sim
mkdir -p $RAW/iphone-6.9 $RAW/iphone-6.3 $RAW/ipad-13 $OUT/previews

# Scenes in App Store order (the number prefix sets the order).
SCENES=(01-win 02-versus 03-midgame 04-overline 05-menu)

device_id() { # newest available device whose name matches $1
  xcrun simctl list devices available -j | python3 -c "
import json,sys,re
d=json.load(sys.stdin)['devices']
hits=[(rt,x) for rt,xs in d.items() if 'iOS' in rt for x in xs if re.fullmatch(sys.argv[1], x['name'])]
hits.sort(key=lambda h: h[0])
print(hits[-1][1]['udid'] if hits else '')" "$1"
}

# App Store Connect screenshot slots: 6.9" (1320×2868), 6.3" (1206×2622), iPad 13" (2064×2752).
IPHONE=$(device_id 'iPhone 1[7-9] Pro Max')
IPHONE_63=$(device_id 'iPhone 1[7-9] Pro')
IPAD=$(device_id 'iPad Pro 13-inch.*')
[[ -n $IPHONE && -n $IPHONE_63 && -n $IPAD ]] || { echo "Need iPhone Pro Max, iPhone Pro and iPad Pro 13-inch simulators"; exit 1; }

echo "Building for Simulator…"
(cd $ROOT && xcodebuild -project FiveInLine.xcodeproj -scheme FiveInLine -configuration Debug \
  -destination "id=$IPHONE" -derivedDataPath $DERIVED CODE_SIGNING_ALLOWED=NO build -quiet)
APP=$(ls -d $DERIVED/Build/Products/Debug-iphonesimulator/*.app | head -1)

prepare() { # boot, clean status bar, light mode, install
  xcrun simctl boot $1 2>/dev/null || true
  xcrun simctl bootstatus $1 -b >/dev/null
  xcrun simctl ui $1 appearance light
  xcrun simctl status_bar $1 override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --operatorName "" --batteryState charged --batteryLevel 100
  xcrun simctl install $1 "$APP"
}

shoot() { # device, folder
  for scene in $SCENES; do
    xcrun simctl terminate $1 $BUNDLE 2>/dev/null || true
    xcrun simctl launch $1 $BUNDLE -demo ${scene#*-} -playerName Sam >/dev/null
    sleep 3
    xcrun simctl io $1 screenshot --type=png $RAW/$2/$scene.png >/dev/null
    echo "  $2/$scene.png"
  done
}

record() { # device, file: records the autoplay game (≈ 2 s lead-in + 21 moves + hold)
  xcrun simctl terminate $1 $BUNDLE 2>/dev/null || true
  xcrun simctl io $1 recordVideo --force $2 &
  local rec=$!
  sleep 1.5
  xcrun simctl launch $1 $BUNDLE -demo autoplay -playerName Sam >/dev/null
  sleep 29
  kill -INT $rec; wait $rec 2>/dev/null || true
  echo "  $2"
}

# device id, folder, record a preview? (one iPhone preview covers every iPhone size)
for entry in "$IPHONE iphone-6.9 yes" "$IPHONE_63 iphone-6.3 no" "$IPAD ipad-13 yes"; do
  parts=(${=entry}); id=$parts[1]; name=$parts[2]
  echo "Capturing $name…"
  prepare $id
  shoot $id $name
  [[ $parts[3] == yes ]] && record $id $RAW/$name-autoplay.mov
  xcrun simctl status_bar $id clear
  xcrun simctl shutdown $id
done

echo "Framing…"
cd $ROOT/Marketing
swift run -q MakeAssets screenshots $RAW $OUT/screenshots
# 24 s previews starting just after the app appears (App Store allows 15–30 s).
swift run -q MakeAssets preview $RAW/iphone-6.9-autoplay.mov $OUT/previews/iphone-preview-886x1920.mp4 886 1920 2.5 24
swift run -q MakeAssets preview $RAW/ipad-13-autoplay.mov $OUT/previews/ipad-preview-1200x1600.mp4 1200 1600 2.5 24
echo "Done: $OUT"
