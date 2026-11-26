import Testing
@testable import FiveCore

@MainActor
private func networkedPair(_ mode: GameSession.Mode = .gameCenter) -> (x: GameSession, o: GameSession) {
    let (a, b) = Loopback.pair()
    let ana = GameSession(mode: mode, transport: a, localName: "Ana")
    let bea = GameSession(mode: mode, transport: b, localName: "Bea")
    return ana.localSide == .x ? (ana, bea) : (bea, ana)
}

@MainActor
private func recordEvents(_ session: GameSession) -> () -> [GameSession.Event] {
    final class Box { var events: [GameSession.Event] = [] }
    let box = Box()
    session.onEvent = { box.events.append($0) }
    return { box.events }
}

/// Plays alternating moves, X first, from the two sessions.
@MainActor
private func play(_ x: GameSession, _ o: GameSession, xs: [Coord], os: [Coord]) {
    for (i, c) in xs.enumerated() {
        x.place(at: c)
        if i < os.count { o.place(at: os[i]) }
    }
}

@MainActor
@Suite struct SessionEvents {
    @Test func localMovesAndOneFinishPerRound() {
        let (x, o) = networkedPair()
        let xEvents = recordEvents(x), oEvents = recordEvents(o)
        play(x, o, xs: (0..<5).map { Coord($0, 0) }, os: (0..<4).map { Coord($0, 1) })

        let xFinishes = xEvents().filter { if case .finished = $0 { true } else { false } }
        #expect(xFinishes.count == 1)
        #expect(xEvents().filter { if case .localMove = $0 { true } else { false } }.count == 5)
        // The loser hears about the end too, but never gets `localMove` for X's marks.
        #expect(oEvents().contains { if case .finished(let out) = $0 { out.winner == .x } else { false } })
        #expect(oEvents().filter { if case .localMove = $0 { true } else { false } }.count == 4)
    }

    @Test func resignAndDrawAreReported() {
        let (x, o) = networkedPair()
        let oEvents = recordEvents(o)
        x.place(at: .origin)
        x.resign()
        #expect(oEvents().last == .finished(.resigned(loser: .x)))

        let same = GameSession(sameDevice: ())
        let events = recordEvents(same)
        same.place(at: .origin)
        same.offerDraw()
        #expect(events().last == .finished(.draw))
    }

    @Test func undoingAWinAllowsANewFinish() {
        let s = GameSession(sameDevice: ())
        let events = recordEvents(s)
        for i in 0..<5 {
            s.place(at: Coord(i, 0))
            if i < 4 { s.place(at: Coord(i, 1)) }
        }
        s.undo()
        s.place(at: Coord(4, 0))
        #expect(events().filter { if case .finished = $0 { true } else { false } }.count == 2)
    }
}

@MainActor
@Suite struct AwardRules {
    @Test func sameDeviceEarnsNothing() {
        var game = Game()
        for i in 0..<5 {
            try! game.place(at: Coord(i, 0))
            if i < 4 { try! game.place(at: Coord(i, 9)) }
        }
        #expect(Awards.forFinish(game.outcome!, game: game, localSide: .x, mode: .sameDevice, onlineWins: 1).isEmpty)
        #expect(Awards.forLocalMove(Coord(4, 0), in: game, mode: .sameDevice).isEmpty)
    }

    @Test func onlineHorizontalQuickWinAsX() {
        var game = Game()
        for i in 0..<5 {
            try! game.place(at: Coord(i, 0))
            if i < 4 { try! game.place(at: Coord(i, 9)) }
        }
        let p = Awards.forFinish(game.outcome!, game: game, localSide: .x, mode: .gameCenter, onlineWins: 3)
        #expect(p[.firstOnlineWin] == 100)
        #expect(p[.quickWin] == 100) // 9 moves
        #expect(p[.tenOnlineWins] == 30)
        #expect(p[.fiftyOnlineWins] == 6)
        #expect(p[.diagonalWin] == nil)
        #expect(p[.winAsO] == nil)
        #expect(p[.firstNearbyWin] == nil)
        #expect(Awards.winningMoveCount(game.outcome!, game: game, localSide: .x) == 9)
    }

    @Test func nearbyDiagonalWinAsO() {
        var game = Game()
        for i in 0..<5 {
            try! game.place(at: Coord(20 + i * 2, 20)) // X, scattered
            try! game.place(at: Coord(i, -i))        // O, anti-diagonal
        }
        #expect(game.outcome?.winner == .o)
        let p = Awards.forFinish(game.outcome!, game: game, localSide: .o, mode: .nearby, onlineWins: 0)
        #expect(p[.firstNearbyWin] == 100)
        #expect(p[.diagonalWin] == 100)
        #expect(p[.winAsO] == 100)
        #expect(p[.firstOnlineWin] == nil)
        #expect(p[.tenOnlineWins] == nil)
    }

    @Test func losingOrDrawingEarnsNothing() {
        var game = Game()
        game.resign(.x)
        #expect(Awards.forFinish(game.outcome!, game: game, localSide: .x, mode: .gameCenter, onlineWins: 0).isEmpty)
        #expect(Awards.forFinish(.draw, game: Game(), localSide: .x, mode: .gameCenter, onlineWins: 0).isEmpty)
    }

    @Test func winByResignationCountsButNotForLineAwards() {
        var game = Game()
        try! game.place(at: .origin)
        game.resign(.o)
        let p = Awards.forFinish(game.outcome!, game: game, localSide: .x, mode: .gameCenter, onlineWins: 10)
        #expect(p[.firstOnlineWin] == 100)
        #expect(p[.tenOnlineWins] == 100)
        #expect(p[.quickWin] == nil)
        #expect(Awards.winningMoveCount(game.outcome!, game: game, localSide: .x) == nil)
    }

    @Test func slowWinIsNotQuick() {
        var game = Game()
        // X wastes moves far away before completing five.
        let xs = [Coord(50, 50), Coord(60, 60), Coord(70, 70)] + (0..<5).map { Coord($0, 0) }
        for (i, c) in xs.enumerated() {
            try! game.place(at: c)
            if i < xs.count - 1 { try! game.place(at: Coord(i * 3, 30)) }
        }
        #expect(game.outcome?.winner == .x)
        #expect(game.moves.count == 15)
        let quick = Awards.forFinish(game.outcome!, game: game, localSide: .x, mode: .gameCenter, onlineWins: 1)[.quickWin]
        #expect(quick == 100) // exactly 15 still counts

        var slower = Game()
        let xs2 = [Coord(50, 50), Coord(60, 60), Coord(70, 70), Coord(80, 80)] + (0..<5).map { Coord($0, 0) }
        for (i, c) in xs2.enumerated() {
            try! slower.place(at: c)
            if i < xs2.count - 1 { try! slower.place(at: Coord(i * 3, 30)) }
        }
        #expect(slower.moves.count == 17)
        #expect(Awards.forFinish(slower.outcome!, game: slower, localSide: .x, mode: .gameCenter, onlineWins: 1)[.quickWin] == nil)
    }

    @Test func sixInARowEarnsOverline() {
        var game = Game()
        let xs = [Coord(0, 0), Coord(1, 0), Coord(2, 0), Coord(4, 0), Coord(5, 0), Coord(3, 0)]
        for (i, c) in xs.enumerated() {
            try! game.place(at: c)
            if i < xs.count - 1 { try! game.place(at: Coord(i * 2, 9)) }
        }
        #expect(!game.isOver)
        #expect(Awards.forLocalMove(Coord(3, 0), in: game, mode: .nearby) == [.overline])
        #expect(Awards.forLocalMove(Coord(0, 0), in: game, mode: .nearby) == [.overline])
        #expect(Awards.forLocalMove(Coord(0, 9), in: game, mode: .nearby).isEmpty)
    }
}
