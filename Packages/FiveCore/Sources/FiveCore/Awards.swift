/// Game Center achievements, decided from game state. Only nearby and online games count:
/// in same-device play one person could earn them all alone.
public enum Award: String, CaseIterable, Sendable {
    case firstOnlineWin
    case firstNearbyWin
    case diagonalWin
    case winAsO
    case tenOnlineWins
    case fiftyOnlineWins
    case overline
    case quickWin
}

public enum Awards {
    /// A five-in-line win within this many moves (both players' moves) earns `quickWin`.
    public static let quickWinMoves = 15

    /// Awards for a mark this device's player just placed: making six or more in a row.
    public static func forLocalMove(_ c: Coord, in game: Game, mode: GameSession.Mode) -> Set<Award> {
        guard mode != .sameDevice else { return [] }
        let overline = Direction.all.contains { game.board.run(through: c, direction: $0).count > Game.winLength }
        return overline ? [.overline] : []
    }

    /// Achievement progress (percent, 0–100) to report after a round. `onlineWins` is the
    /// player's total of online wins including this round.
    public static func forFinish(_ outcome: GameOutcome, game: Game, localSide: Player?,
                                 mode: GameSession.Mode, onlineWins: Int) -> [Award: Double] {
        guard mode != .sameDevice, let localSide, outcome.winner == localSide else { return [:] }
        var progress: [Award: Double] = [:]
        if localSide == .o { progress[.winAsO] = 100 }
        switch mode {
        case .gameCenter:
            progress[.firstOnlineWin] = 100
            progress[.tenOnlineWins] = min(100, Double(onlineWins) * 10)
            progress[.fiftyOnlineWins] = min(100, Double(onlineWins) * 2)
        case .nearby:
            progress[.firstNearbyWin] = 100
        case .sameDevice:
            break
        }
        // Line-based awards need a real five, not a resignation.
        if case .win(_, let line) = outcome {
            if line.count >= 2, line[0].x != line[1].x, line[0].y != line[1].y { progress[.diagonalWin] = 100 }
            if game.moves.count <= quickWinMoves { progress[.quickWin] = 100 }
        }
        return progress
    }

    /// Moves in the game if this device's player won with a line of five (for the fastest-win leaderboard).
    public static func winningMoveCount(_ outcome: GameOutcome, game: Game, localSide: Player?) -> Int? {
        guard case .win(let winner, _) = outcome, winner == localSide else { return nil }
        return game.moves.count
    }
}
