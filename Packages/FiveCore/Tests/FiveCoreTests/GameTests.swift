import Testing
@testable import FiveCore

/// Plays X at `xs` and O at `os`, alternating X first. O fills in with far-away filler moves
/// when it has fewer listed moves than X. Returns the outcome after the last move.
@discardableResult
private func play(_ game: inout Game, xs: [Coord], os: [Coord] = []) throws -> GameOutcome? {
    var filler = (0..<100).map { Coord(1000 + $0 * 3, 1000) }.makeIterator()
    var oMoves = os.makeIterator()
    var result: GameOutcome?
    for (i, x) in xs.enumerated() {
        result = try game.place(at: x)
        if i < xs.count - 1 {
            try game.place(at: oMoves.next() ?? filler.next()!)
        }
    }
    return result
}

private func line(from start: Coord, _ d: Direction, count: Int) -> [Coord] {
    (0..<count).map { start.offset(by: d, $0) }
}

@Suite struct WinDetection {
    @Test(arguments: Direction.all)
    func exactlyFiveWins(_ d: Direction) throws {
        var game = Game()
        let five = line(from: Coord(-2, 3), d, count: 5)
        let outcome = try play(&game, xs: five)
        guard case .win(let p, let winning)? = outcome else {
            Issue.record("expected a win, got \(String(describing: outcome))"); return
        }
        #expect(p == .x)
        #expect(Set(winning) == Set(five))
        #expect(game.isOver)
    }

    @Test func fourIsNotAWin() throws {
        var game = Game()
        #expect(try play(&game, xs: line(from: .origin, .horizontal, count: 4)) == nil)
    }

    @Test(arguments: [6, 7])
    func overlineDoesNotWin(_ n: Int) throws {
        // Build 1..n-1 contiguous except a gap, then fill the gap so the result is n long.
        var game = Game()
        var cells = line(from: .origin, .horizontal, count: n)
        let gap = cells.remove(at: 2)
        try play(&game, xs: cells)
        try game.place(at: Coord(50, 50)) // O
        #expect(try game.place(at: gap) == nil)
        #expect(!game.isOver)
    }

    @Test func fillingGapToMakeExactlyFiveWins() throws {
        // Joining 2 + gap + 2 = exactly five wins.
        var game = Game()
        try play(&game, xs: [Coord(0, 0), Coord(1, 0), Coord(3, 0), Coord(4, 0)])
        try game.place(at: Coord(0, 9)) // O
        let outcome = try game.place(at: Coord(2, 0))
        #expect(outcome?.winner == .x)
    }

    @Test func gapFillMakingSixDoesNotWin() throws {
        // XXX_XX -> filling the gap makes six.
        var game = Game()
        try play(&game, xs: [Coord(0, 0), Coord(1, 0), Coord(2, 0), Coord(4, 0), Coord(5, 0)])
        try game.place(at: Coord(0, 9)) // O
        #expect(try game.place(at: Coord(3, 0)) == nil)
    }

    @Test func fiveInOneDirectionWinsEvenWithOverlineInAnother() throws {
        // The final stone at (0,0) completes a horizontal six and a vertical five.
        var game = Game()
        let horizontal = [-3, -2, -1, 1, 2].map { Coord($0, 0) }
        let vertical = [1, 2, 3, 4].map { Coord(0, $0) }
        try play(&game, xs: horizontal + vertical)
        try game.place(at: Coord(40, 40)) // O
        let outcome = try game.place(at: .origin)
        guard case .win(.x, let winning)? = outcome else {
            Issue.record("expected X to win"); return
        }
        #expect(Set(winning) == Set((0...4).map { Coord(0, $0) }))
    }

    @Test func opponentStoneBreaksLine() throws {
        var game = Game()
        try play(&game, xs: [Coord(0, 0), Coord(1, 0), Coord(3, 0), Coord(4, 0)], os: [Coord(2, 0)])
        try game.place(at: Coord(9, 9)) // O
        #expect(try game.place(at: Coord(5, 0)) == nil)
    }

    @Test func oCanWin() throws {
        var game = Game()
        let xs = [Coord(0, 9), Coord(2, 9), Coord(4, 9), Coord(6, 9), Coord(8, 9), Coord(10, 9)]
        let os = line(from: .origin, .diagonal, count: 5)
        var outcome: GameOutcome?
        for i in 0..<5 {
            try game.place(at: xs[i])
            outcome = try game.place(at: os[i])
        }
        #expect(outcome?.winner == .o)
    }
}

@Suite struct Rules {
    @Test func xMovesFirstAndTurnsAlternate() throws {
        var game = Game()
        #expect(game.current == .x)
        try game.place(at: .origin)
        #expect(game.current == .o)
        #expect(game.board[.origin] == .x)
        try game.place(at: Coord(1, 0))
        #expect(game.current == .x)
        #expect(game.board[Coord(1, 0)] == .o)
    }

    @Test func occupiedCellRejected() throws {
        var game = Game()
        try game.place(at: .origin)
        #expect(throws: MoveError.occupied) { try game.place(at: .origin) }
        #expect(game.moves.count == 1)
    }

    @Test func noMovesAfterGameOver() throws {
        var game = Game()
        try play(&game, xs: line(from: .origin, .vertical, count: 5))
        #expect(throws: MoveError.gameOver) { try game.place(at: Coord(-5, -5)) }
    }

    @Test func boardGrowsWithNegativeCoordinates() throws {
        var game = Game()
        #expect(game.board.bounds == nil)
        try game.place(at: .origin)
        try game.place(at: Coord(-7, 12))
        #expect(game.board.bounds == Board.Bounds(minX: -7, maxX: 0, minY: 0, maxY: 12))
    }

    @Test func undoRestoresStateAndBounds() throws {
        var game = Game()
        try game.place(at: .origin)
        try game.place(at: Coord(10, 10))
        let undone = game.undo()
        #expect(undone)
        #expect(game.current == .o)
        #expect(game.board[Coord(10, 10)] == nil)
        #expect(game.board.bounds == Board.Bounds(minX: 0, maxX: 0, minY: 0, maxY: 0))
    }

    @Test func undoReopensWonGame() throws {
        var game = Game()
        try play(&game, xs: line(from: .origin, .horizontal, count: 5))
        #expect(game.isOver)
        let undone = game.undo()
        #expect(undone)
        #expect(!game.isOver)
    }

    @Test func resignAndDraw() {
        var game = Game()
        game.resign(.x)
        #expect(game.outcome == .resigned(loser: .x))
        #expect(game.outcome?.winner == .o)
        let undone = game.undo()
        #expect(!undone)

        var other = Game()
        other.agreeDraw()
        #expect(other.outcome == .draw)
        #expect(other.outcome?.winner == nil)
    }
}

@Suite struct Messages {
    @Test(arguments: [
        WireMessage.hello(version: 1, nonce: .max, name: "Ana"),
        .move(seq: 3, coord: Coord(-4, 7)),
        .resign, .offerDraw, .acceptDraw, .declineDraw, .rematch,
    ])
    func roundTrip(_ m: WireMessage) throws {
        #expect(try WireMessage.decode(m.encoded()) == m)
    }
}
