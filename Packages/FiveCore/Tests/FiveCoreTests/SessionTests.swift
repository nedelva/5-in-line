import Foundation
import Testing
@testable import FiveCore

/// In-memory link between two sessions. Delivery is synchronous, so each call settles immediately.
@MainActor
final class Loopback: BufferedTransport, GameTransport {
    weak var peer: Loopback?
    let opponentName: String
    private(set) var sent: [WireMessage] = []

    init(opponentName: String) { self.opponentName = opponentName }

    func send(_ message: WireMessage) {
        guard !isClosed, let data = encode(message) else { return }
        sent.append(message)
        peer?.deliver(data)
    }

    func close() {
        markClosed()
        peer?.reportDisconnect("\(peer?.opponentName ?? "") left.")
    }

    /// Delivers a message as if the opponent had sent it.
    func inject(_ message: WireMessage) { deliver(try! message.encoded()) }

    static func pair() -> (Loopback, Loopback) {
        let a = Loopback(opponentName: "Bea"), b = Loopback(opponentName: "Ana")
        a.peer = b; b.peer = a
        return (a, b)
    }
}

@MainActor
private func connectedPair() -> (ana: GameSession, bea: GameSession, anaLink: Loopback, beaLink: Loopback) {
    let (a, b) = Loopback.pair()
    let ana = GameSession(mode: .nearby, transport: a, localName: "Ana")
    let bea = GameSession(mode: .nearby, transport: b, localName: "Bea")
    return (ana, bea, a, b)
}

@MainActor
private func xAndO(_ s: (ana: GameSession, bea: GameSession, anaLink: Loopback, beaLink: Loopback)) -> (x: GameSession, o: GameSession) {
    s.ana.localSide == .x ? (s.ana, s.bea) : (s.bea, s.ana)
}

@MainActor
@Suite struct NetworkedSession {
    @Test func handshakeAssignsOppositeSides() {
        let s = connectedPair()
        #expect(s.ana.phase == .playing)
        #expect(s.bea.phase == .playing)
        #expect(s.ana.localSide != nil)
        #expect(s.ana.localSide == s.bea.localSide?.other)
        #expect(s.ana.opponentName == "Bea")
        #expect(s.bea.opponentName == "Ana")
        let (x, o) = xAndO(s)
        #expect(x.isMyTurn)
        #expect(!o.isMyTurn)
    }

    @Test func movesSyncAndTurnsAreEnforced() {
        let (x, o) = xAndO(connectedPair())
        o.place(at: .origin) // not O's turn: ignored
        #expect(x.game.moves.isEmpty && o.game.moves.isEmpty)

        x.place(at: .origin)
        #expect(o.game.board[.origin] == .x)
        #expect(o.isMyTurn && !x.isMyTurn)

        x.place(at: Coord(1, 1)) // X again: ignored
        o.place(at: .origin) // occupied: ignored
        #expect(o.game.moves.count == 1)

        o.place(at: Coord(1, 0))
        #expect(x.game == o.game)
    }

    @Test func winIsSeenByBothAndRematchSwapsSides() {
        let s = connectedPair()
        let (x, o) = xAndO(s)
        for i in 0..<5 {
            x.place(at: Coord(i, 0))
            if i < 4 { o.place(at: Coord(i, 1)) }
        }
        #expect(x.game.outcome?.winner == .x)
        #expect(o.game.outcome == x.game.outcome)
        #expect(x.score == (1, 0))
        #expect(o.score == (0, 1))

        x.requestRematch()
        #expect(x.game.isOver && x.rematchRequestedByMe && o.rematchRequestedByOpponent)
        o.requestRematch()
        #expect(x.round == 2 && o.round == 2)
        #expect(x.game.moves.isEmpty && o.game.moves.isEmpty)
        #expect(x.localSide == .o && o.localSide == .x)
        #expect(o.isMyTurn) // the previous O now moves first
        #expect(x.score == (1, 0)) // score follows the player, not the symbol
    }

    @Test func resignPropagates() {
        let (x, o) = xAndO(connectedPair())
        x.place(at: .origin)
        o.resign()
        #expect(x.game.outcome == .resigned(loser: .o))
        #expect(o.game.outcome == x.game.outcome)
    }

    @Test func drawOfferAcceptAndDecline() {
        let (x, o) = xAndO(connectedPair())
        x.place(at: .origin)
        x.offerDraw()
        #expect(o.drawOfferedByOpponent)
        o.respondToDrawOffer(accept: false)
        #expect(!x.drawOfferedByMe)
        #expect(x.notice != nil)
        #expect(!x.game.isOver)

        o.offerDraw()
        x.respondToDrawOffer(accept: true)
        #expect(x.game.outcome == .draw && o.game.outcome == .draw)
    }

    @Test func desyncEndsTheGame() {
        let s = connectedPair()
        let (x, o) = xAndO(s)
        x.place(at: .origin)
        // A move with the wrong sequence number.
        let oLink = o === s.ana ? s.anaLink : s.beaLink
        oLink.inject(.move(seq: 5, coord: Coord(3, 3)))
        guard case .ended = o.phase else { Issue.record("expected the session to end"); return }
    }

    @Test func illegalRemoteMoveEndsTheGame() {
        let s = connectedPair()
        let (x, _) = xAndO(s)
        let xLink = x === s.ana ? s.anaLink : s.beaLink
        // X's own turn, so any move "from O" now is out of turn.
        xLink.inject(.move(seq: 0, coord: .origin))
        guard case .ended = x.phase else { Issue.record("expected the session to end"); return }
    }

    @Test func versionMismatchIsReported() {
        let (a, _) = Loopback.pair()
        let session = GameSession(mode: .gameCenter, transport: a, localName: "Ana")
        a.inject(.hello(version: 999, nonce: 1, name: "Old"))
        guard case .ended = session.phase else { Issue.record("expected the session to end"); return }
    }

    @Test func repeatedHelloIsIgnored() throws {
        let s = connectedPair()
        let hello = try #require(s.beaLink.sent.first)
        s.anaLink.inject(hello)
        #expect(s.ana.phase == .playing)
        s.anaLink.inject(.hello(version: WireMessage.protocolVersion, nonce: 42, name: "Mallory"))
        #expect(s.ana.phase != .playing)
    }

    @Test func silentOpponentTimesOut() async throws {
        let link = Loopback(opponentName: "Bea") // no peer: the hello goes nowhere
        let session = GameSession(mode: .gameCenter, transport: link, localName: "Ana",
                                  handshakeTimeout: .milliseconds(50))
        #expect(session.phase == .handshaking)
        try await Task.sleep(for: .milliseconds(300))
        guard case .ended = session.phase else { Issue.record("still \(session.phase)"); return }
    }

    @Test func disconnectEndsTheGame() {
        let s = connectedPair()
        s.anaLink.close()
        guard case .ended = s.bea.phase else { Issue.record("expected the session to end"); return }
        #expect(!s.bea.isMyTurn)
    }

    @Test func undoIsUnavailableOnline() {
        let (x, _) = xAndO(connectedPair())
        x.place(at: .origin)
        #expect(!x.canUndo)
    }
}

@MainActor
@Suite struct SameDeviceSession {
    @Test func bothSidesPlayFromOneDevice() {
        let s = GameSession(sameDevice: ())
        #expect(s.phase == .playing)
        s.place(at: .origin)
        s.place(at: Coord(1, 0))
        #expect(s.game.board[Coord(1, 0)] == .o)
        #expect(s.canUndo)
        s.undo()
        #expect(s.game.moves.count == 1)
    }

    @Test func playAgainKeepsScore() {
        let s = GameSession(sameDevice: ())
        for i in 0..<5 {
            s.place(at: Coord(0, i))
            if i < 4 { s.place(at: Coord(1, i)) }
        }
        #expect(s.game.outcome?.winner == .x)
        #expect(s.scoreLine == "X 1 – 0 O")
        s.undo() // taking back the winning move also takes back the point
        #expect(s.scoreLine == "X 0 – 0 O")
        s.place(at: Coord(0, 4))
        s.requestRematch()
        #expect(s.round == 2 && s.game.moves.isEmpty)
        #expect(s.scoreLine == "X 1 – 0 O")
    }

    @Test func resignInSameDeviceGivesWinToOtherSide() {
        let s = GameSession(sameDevice: ())
        s.place(at: .origin)
        s.resign() // O to move, so O resigns
        #expect(s.game.outcome?.winner == .x)
        #expect(!s.canUndo)
    }
}
