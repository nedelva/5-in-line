# Game Center: leaderboards and achievements

Enter these in App Store Connect → your app → **Game Center**, or in Xcode's Game Center editor
(`GameCenterResources.gamekit`), which can sync them to App Store Connect.
The IDs must match exactly: the app reports to them from
`App/Transport/GameCenterProgress.swift`, and the rules live in `Packages/FiveCore/Sources/FiveCore/Awards.swift`.

Only **nearby** and **online** games count; same-device games don't, because one person could
earn everything alone. Leaderboards only use **online (Game Center)** games, so scores can't be
farmed with two devices on a desk.

Achievements can't be removed once a version that uses them is live, so double-check before release.

## Leaderboards (type: Classic)

| Reference name | Leaderboard ID | Score format | Submission | Sort | Score range | Display name | Suffix (singular / plural) |
|---|---|---|---|---|---|---|---|
| Online Wins | `com.nedelva.fiveinline.leaderboard.online_wins` | Integer | Best Score | High to Low | 1 – 1000000 | Online Wins | ` win` / ` wins` |
| Fastest Win | `com.nedelva.fiveinline.leaderboard.fastest_win` | Integer | Best Score | Low to High | 9 – 100000 | Fastest Win | ` move` / ` moves` |

- **Online Wins:** the player's total online wins, including wins by resignation. The count is
  kept on the device and topped up from this leaderboard after sign-in, so it follows the player
  across devices.
- **Fastest Win:** the total number of moves (both players') in an online game the player won
  with five in a row. The minimum possible is 9.

## Achievements

Not achievable more than once. Points total 275 of the 1,000 allowed. Images are in
`Marketing/Output/achievements/` (1024×1024 PNG, no transparency). Regenerate them with
`swift run MakeAssets achievements Output/achievements`.

| Reference name | Achievement ID | Points | Hidden | Display name | Pre-earned description | Earned description | Image |
|---|---|---|---|---|---|---|---|
| First Online Win | `com.nedelva.fiveinline.achievement.first_online_win` | 10 | No | Online Debut | Win a game online with Game Center. | You won your first online game. | `first_online_win.png` |
| First Nearby Win | `com.nedelva.fiveinline.achievement.first_nearby_win` | 10 | No | Across the Table | Win a game against a nearby friend. | You beat a friend nearby. | `first_nearby_win.png` |
| Diagonal Win | `com.nedelva.fiveinline.achievement.diagonal_win` | 20 | No | On the Slant | Win with a diagonal line of five. | You won with a diagonal line. | `diagonal_win.png` |
| Win as O | `com.nedelva.fiveinline.achievement.win_as_o` | 20 | No | Second to None | Win a game playing O, the side that moves second. | You won as O. | `win_as_o.png` |
| Quick Win | `com.nedelva.fiveinline.achievement.quick_win` | 30 | No | Lightning Line | Win with five in a row within 15 moves (both players' moves). | You won in 15 moves or fewer. | `quick_win.png` |
| Overline | `com.nedelva.fiveinline.achievement.overline` | 25 | **Yes** | Too Much | Make six in a row. It doesn't count! | You made six in a row. Exactly five wins, remember? | `overline.png` |
| 10 Online Wins | `com.nedelva.fiveinline.achievement.online_wins_10` | 40 | No | Ten Lines | Win 10 games online. | You won 10 online games. | `online_wins_10.png` |
| 50 Online Wins | `com.nedelva.fiveinline.achievement.online_wins_50` | 120 | No | Line Master | Win 50 games online. | You won 50 online games. | `online_wins_50.png` |

"10 Online Wins" and "50 Online Wins" show progress as you go: each online win adds 10% and 2%.
