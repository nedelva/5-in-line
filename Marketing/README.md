# App Store artwork

All store assets are generated from code, so they stay in sync with the app. Captures come from
the real app running in the iOS Simulator; the debug-only demo scenes in `App/Demo/DemoMode.swift`
set up the positions.

## Regenerate everything

```sh
cd Marketing
swift run MakeAssets icon ../App/Assets.xcassets/AppIcon.appiconset/icon-1024.png
swift run MakeAssets art Output/creative
swift run MakeAssets achievements Output/achievements
./capture.sh                # screenshots + app previews into Output/ (needs the iOS Simulator runtime)
```

## What to upload where (App Store Connect)

| File | Where | Spec |
|---|---|---|
| `Output/creative/header-3840x1646.png` | App Store → Product page header | 21:9 PNG, art inside 1646×661 safe area |
| `Output/creative/search-results-3840x2560.png` | App Store → Search results creative asset | 3:2, art inside 2168×1030 safe area |
| `Output/creative/universal-5244x2950.png` | Alternative: one asset for both placements | 16:9 PNG, art inside 1402×962 safe area |
| `Output/screenshots/iphone-6.9/*.png` | iPhone 6.9" Display screenshots | 1320×2868, upload in file order |
| `Output/screenshots/iphone-6.3/*.png` | iPhone 6.3" Display screenshots (required slot) | 1206×2622, upload in file order |
| `Output/screenshots/ipad-13/*.png` | iPad 13" Display screenshots | 2064×2752, upload in file order |
| `Output/previews/iphone-preview-886x1920.mp4` | iPhone 6.9" Display app preview | 24 s, 30 fps, H.264 + silent stereo AAC |
| `Output/previews/ipad-preview-1200x1600.mp4` | iPad 13" Display app preview | 24 s, 30 fps, H.264 + silent stereo AAC |

`check-safe-area-*.png` files show the safe area as a green outline. They are for checking only;
don't upload them.

The app icon is built into the app (`App/Assets.xcassets/AppIcon.appiconset`); App Store Connect
takes it from the uploaded build.

Store text (promotional text, keywords, description): [AppStoreText.md](AppStoreText.md).
Game Center leaderboards and achievements to set up: [GameCenter.md](GameCenter.md).

Notes:
- Creative assets (header and search results) appear on iOS/iPadOS 27 and later. Without them, the
  App Store shows the screenshots and previews instead.
- For each preview, pick the poster frame in App Store Connect. The final winning position
  (around 20 s) makes a good one.
- The screenshot captions are in English. Edit `Screenshots.captions` in
  `Sources/MakeAssets/Screenshots.swift` to change or localize them.
- The "Play your way: same device, nearby or online" screenshot mentions online play. Keep it only
  if Game Center is enabled in the build you submit.
