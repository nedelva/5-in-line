import Foundation
@preconcurrency import GameKit
import FiveCore

/// Reports achievements and leaderboard scores for nearby and online games.
/// The IDs must match the ones configured in App Store Connect (see Marketing/GameCenter.md).
@MainActor
final class GameCenterProgress {
    static let shared = GameCenterProgress()

    enum Leaderboard {
        /// Total online wins, high to low.
        static let onlineWins = "com.nedelva.fiveinline.leaderboard.online_wins"
        /// Fewest moves in an online game won with a line of five, low to high.
        static let fastestWin = "com.nedelva.fiveinline.leaderboard.fastest_win"
    }

    static func identifier(for award: Award) -> String {
        let suffix = switch award {
        case .firstOnlineWin: "first_online_win"
        case .firstNearbyWin: "first_nearby_win"
        case .diagonalWin: "diagonal_win"
        case .winAsO: "win_as_o"
        case .tenOnlineWins: "online_wins_10"
        case .fiftyOnlineWins: "online_wins_50"
        case .overline: "overline"
        case .quickWin: "quick_win"
        }
        return "com.nedelva.fiveinline.achievement.\(suffix)"
    }

    private static let onlineWinsKey = "gameCenter.onlineWins"

    /// Online wins so far, kept locally and topped up from the leaderboard after sign-in, so the
    /// count follows the player across devices.
    private(set) var onlineWins: Int {
        get { UserDefaults.standard.integer(forKey: Self.onlineWinsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.onlineWinsKey) }
    }

    private var isSignedIn: Bool { GKLocalPlayer.local.isAuthenticated }

    /// Starts listening to a session. Same-device games don't count.
    func track(_ session: GameSession) {
        guard session.mode != .sameDevice else { return }
        session.onEvent = { [weak self, weak session] event in
            guard let self, let session else { return }
            self.handle(event, in: session)
        }
    }

    private func handle(_ event: GameSession.Event, in session: GameSession) {
        guard isSignedIn else { return }
        switch event {
        case .localMove(let coord):
            let earned = Awards.forLocalMove(coord, in: session.game, mode: session.mode)
            report(Dictionary(uniqueKeysWithValues: earned.map { ($0, 100.0) }))

        case .finished(let outcome):
            if session.mode == .gameCenter, outcome.winner != nil, outcome.winner == session.localSide {
                onlineWins += 1
                submit(onlineWins, to: Leaderboard.onlineWins)
                if let moves = Awards.winningMoveCount(outcome, game: session.game, localSide: session.localSide) {
                    submit(moves, to: Leaderboard.fastestWin)
                }
            }
            report(Awards.forFinish(outcome, game: session.game, localSide: session.localSide,
                                    mode: session.mode, onlineWins: onlineWins))
        }
    }

    /// After sign-in: take the higher of the local count and the player's leaderboard score.
    func syncOnlineWins() async {
        guard isSignedIn else { return }
        do {
            guard let board = try await GKLeaderboard.loadLeaderboards(IDs: [Leaderboard.onlineWins]).first else { return }
            let (entry, _) = try await board.loadEntries(for: [GKLocalPlayer.local], timeScope: .allTime)
            if let entry, entry.score > onlineWins { onlineWins = entry.score }
        } catch {
            // Offline or leaderboard not set up yet: keep the local count.
        }
    }

    private func report(_ progress: [Award: Double]) {
        guard !progress.isEmpty else { return }
        let achievements = progress.map { award, percent in
            let achievement = GKAchievement(identifier: Self.identifier(for: award))
            achievement.percentComplete = percent
            achievement.showsCompletionBanner = true
            return achievement
        }
        Task { try? await GKAchievement.report(achievements) }
    }

    private func submit(_ score: Int, to leaderboardID: String) {
        Task {
            try? await GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local,
                                                 leaderboardIDs: [leaderboardID])
        }
    }
}
