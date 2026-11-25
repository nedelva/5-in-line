# Five in Line

A two-player game for iPhone, iPad and Mac. Players take turns placing **X** and **O** on a board
that grows as they play. The first to line up **exactly five** marks in a row (across, down or
diagonally) wins. A line of six or more does not count.

## Ways to play

| Mode | How it connects |
|---|---|
| Same device | Both players take turns on one iPhone, iPad or Mac. Undo is allowed. |
| Nearby | MultipeerConnectivity: shared WiFi, peer-to-peer WiFi or Bluetooth, chosen automatically. No internet or account needed. |
| Online | Apple Game Center real-time match: quick match with anyone, or invite a friend. |

In networked games, a random handshake picks who plays X (X moves first). Sides swap on every
rematch. Both devices run the same rules engine and check every move, so if the two games ever
disagree, the match stops instead of carrying on silently.

## Project layout

```
project.yml                    XcodeGen spec (source of truth for FiveInLine.xcodeproj)
Packages/FiveCore/             Rules, network protocol and game session (no UI), with tests
  Sources/FiveCore/
    Board.swift, Game.swift    Sparse unbounded board, exactly-five win detection
    WireMessage.swift          Messages exchanged between devices
    GameSession.swift          One match: turns, handshake, draw/rematch, score
    GameTransport.swift        Interface the network links implement
App/
  Transport/NearbyTransport.swift      MultipeerConnectivity lobby + link
  Transport/GameCenterTransport.swift  Game Center sign-in, matchmaking + GKMatch link
  Views/                               SwiftUI: menu, lobbies, game screen, board
```

## Building

Requirements: Xcode 26 or later. Deployment targets are iOS/iPadOS 18 and macOS 15.

```sh
brew install xcodegen      # once
xcodegen generate          # after adding/removing files or editing project.yml
open FiveInLine.xcodeproj
```

In Xcode, select the **FiveInLine** target, then under *Signing & Capabilities* choose your team.
A free Personal Team is enough. Pick an iPhone, iPad or "My Mac" destination and run.

Game Center is **off by default** (`ENABLE_GAME_CENTER: "NO"` in `project.yml`). Its entitlement
needs a provisioning profile from a paid developer team, and Xcode refuses to build without one.
With it off, same-device and nearby play work normally; the Online screen shows that Game Center
is unavailable. See *Setting up Game Center* below to turn it on.

Board controls: drag to pan, pinch (or ⌘+ / ⌘−) to zoom, **Fit** (⌘0) to show the whole board.

Run the rules and session tests:

```sh
cd Packages/FiveCore && swift test
```

## Testing nearby play

Run the app on two devices, for example the Mac plus an iPhone, or the Mac plus an iOS Simulator.
On both, open **Nearby**. Each device lists the other; tap **Invite** on one and accept on the other.
The first time, iOS asks for local network permission; allow it.

With only a Mac, start a second copy of the built app with `open -n "path/to/Five in Line.app"`.
Give the two copies different names on the menu screen so you can tell them apart in the lobby.

## Setting up Game Center

Game Center needs a paid Apple Developer Program membership:

1. In [App Store Connect](https://appstoreconnect.apple.com), create an app record using the bundle ID
   `com.nedelva.FiveInLine` (or change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` to your own).
2. On the app's page, under *Services → Game Center*, enable Game Center.
3. In `project.yml`, set `ENABLE_GAME_CENTER: "YES"` and run `xcodegen generate`. This switches to
   the entitlement files in `App/Entitlements/` that include Game Center. Then select your paid team
   in Xcode so it can create the matching provisioning profile.
4. Create sandbox testers under *Users and Access → Sandbox*. Sign in with them on two real devices
   (Settings → Game Center), then start **Online → Quick match** on both.

## License

LGPL 2.1, see [LICENSE](LICENSE).
