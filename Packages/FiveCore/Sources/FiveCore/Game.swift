public enum GameOutcome: Equatable, Sendable {
    /// `line` holds the five winning cells in order.
    case win(Player, line: [Coord])
    case resigned(loser: Player)
    case draw

    public var winner: Player? {
        switch self {
        case .win(let p, _): p
        case .resigned(let loser): loser.other
        case .draw: nil
        }
    }
}

public enum MoveError: Error, Equatable, Sendable {
    case occupied
    case gameOver
}

/// Rules of the game: players alternate, X moves first, and the first to make a line of
/// *exactly* five wins. Lines of six or more (overlines) do not count.
public struct Game: Sendable, Equatable {
    public static let winLength = 5

    public private(set) var board = Board()
    public private(set) var moves: [Coord] = []
    public private(set) var outcome: GameOutcome?

    public init() {}

    /// The player whose turn it is.
    public var current: Player { moves.count.isMultiple(of: 2) ? .x : .o }
    public var isOver: Bool { outcome != nil }
    public var lastMove: Coord? { moves.last }

    public func canPlace(at c: Coord) -> Bool {
        !isOver && board[c] == nil
    }

    /// Places the current player's mark at `c`. Returns the outcome if the move ended the game.
    @discardableResult
    public mutating func place(at c: Coord) throws(MoveError) -> GameOutcome? {
        guard !isOver else { throw .gameOver }
        guard board[c] == nil else { throw .occupied }
        let player = current
        board.set(player, at: c)
        moves.append(c)
        if let line = Self.winningLine(on: board, through: c) {
            outcome = .win(player, line: line)
        }
        return outcome
    }

    /// A line of exactly `winLength` through `c`, if any direction has one.
    public static func winningLine(on board: Board, through c: Coord) -> [Coord]? {
        for d in Direction.all {
            let line = board.run(through: c, direction: d)
            if line.count == winLength { return line }
        }
        return nil
    }

    /// Takes back the last move (same-device play only). Re-opens a game that ended by a win.
    @discardableResult
    public mutating func undo() -> Bool {
        switch outcome {
        case nil, .win: break
        case .resigned, .draw: return false
        }
        guard let last = moves.popLast() else { return false }
        board.remove(at: last)
        outcome = nil
        return true
    }

    public mutating func resign(_ player: Player) {
        guard !isOver else { return }
        outcome = .resigned(loser: player)
    }

    public mutating func agreeDraw() {
        guard !isOver else { return }
        outcome = .draw
    }
}
