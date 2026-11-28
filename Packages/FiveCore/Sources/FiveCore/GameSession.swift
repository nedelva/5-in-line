import Foundation
import Observation

/// Owns one match: the rules engine plus, for networked play, the link to the opponent.
/// Both devices run the same `Game` and validate every move, so they cannot drift apart silently.
@MainActor
@Observable
public final class GameSession: Identifiable {
    public enum Mode: Sendable { case sameDevice, nearby, gameCenter }

    /// Things worth reacting to outside the session, such as Game Center achievements.
    public enum Event: Equatable, Sendable {
        /// This device's player placed a mark at the coordinate.
        case localMove(Coord)
        /// The round ended (win, resignation or draw). Sent once per round.
        case finished(GameOutcome)
    }

    public enum Phase: Equatable, Sendable {
        /// Networked: waiting for the opponent's hello.
        case handshaking
        case playing
        /// The link is gone or the peers disagreed; the game can't continue.
        case ended(String)
    }

    public let id = UUID()
    public let mode: Mode
    public private(set) var game = Game()
    public private(set) var phase: Phase
    /// The side this device plays. `nil` for same-device play (both sides are local).
    public private(set) var localSide: Player?
    public private(set) var opponentName: String
    public private(set) var round = 1
    /// Same device: wins for X and O. Networked: wins for this device's player and the opponent
    /// (sides swap every round, so counting by symbol would be misleading).
    public private(set) var score = (first: 0, second: 0)

    // Draw / rematch negotiation (networked only).
    public private(set) var drawOfferedByOpponent = false
    public private(set) var drawOfferedByMe = false
    public private(set) var notice: String?
    public private(set) var rematchRequestedByMe = false
    public private(set) var rematchRequestedByOpponent = false

    @ObservationIgnored public var onEvent: ((Event) -> Void)?
    /// Whether `.finished` was already sent for the current round.
    @ObservationIgnored private var finishReported = false

    private let transport: GameTransport?
    private let localName: String
    private let localNonce = UInt64.random(in: 0...UInt64.max)
    /// The nonce from the opponent's hello, once received.
    private var opponentNonce: UInt64?
    @ObservationIgnored private var handshakeTimer: Task<Void, Never>?

    public init(sameDevice: ()) {
        mode = .sameDevice
        transport = nil
        localName = ""
        opponentName = ""
        phase = .playing
    }

    /// - Parameter handshakeTimeout: how long to wait for the opponent's hello before giving up.
    public init(mode: Mode, transport: GameTransport, localName: String,
                handshakeTimeout: Duration = .seconds(30)) {
        self.mode = mode
        self.transport = transport
        self.localName = localName
        self.opponentName = transport.opponentName
        phase = .handshaking
        transport.onDisconnect = { [weak self] reason in self?.linkLost(reason) }
        transport.onMessage = { [weak self] message in self?.receive(message) }
        transport.send(.hello(version: WireMessage.protocolVersion, nonce: localNonce, name: localName))
        handshakeTimer = Task { [weak self] in
            try? await Task.sleep(for: handshakeTimeout)
            guard !Task.isCancelled, let self, self.phase == .handshaking else { return }
            self.fail("Couldn't reach \(self.opponentName). Please try again.")
        }
    }

    public var isNetworked: Bool { transport != nil }

    /// Whether a tap on the board by this device's user may place a mark now.
    public var isMyTurn: Bool {
        guard phase == .playing, !game.isOver else { return false }
        guard let localSide else { return true }
        return game.current == localSide
    }

    public func canPlace(at c: Coord) -> Bool { isMyTurn && game.canPlace(at: c) }

    public func place(at c: Coord) {
        guard canPlace(at: c) else { return }
        let seq = game.moves.count
        do {
            try game.place(at: c)
        } catch {
            return
        }
        notice = nil
        transport?.send(.move(seq: seq, coord: c))
        onEvent?(.localMove(c))
        roundMayHaveEnded()
    }

    // MARK: Actions

    public var canUndo: Bool {
        guard !isNetworked, !game.moves.isEmpty else { return false }
        switch game.outcome {
        case nil, .win: return true
        case .resigned, .draw: return false
        }
    }

    public func undo() {
        guard canUndo else { return }
        let previousWinner = game.outcome?.winner
        guard game.undo() else { return }
        if let previousWinner { adjustScore(for: previousWinner, by: -1) }
        finishReported = game.isOver
    }

    public func resign() {
        guard phase == .playing, !game.isOver else { return }
        game.resign(localSide ?? game.current)
        transport?.send(.resign)
        roundMayHaveEnded()
    }

    public func offerDraw() {
        guard phase == .playing, !game.isOver else { return }
        if !isNetworked {
            game.agreeDraw()
            roundMayHaveEnded()
            return
        }
        guard !drawOfferedByMe else { return }
        drawOfferedByMe = true
        notice = "Draw offered. Waiting for \(opponentName)…"
        transport?.send(.offerDraw)
    }

    public func respondToDrawOffer(accept: Bool) {
        guard drawOfferedByOpponent else { return }
        drawOfferedByOpponent = false
        transport?.send(accept ? .acceptDraw : .declineDraw)
        if accept {
            game.agreeDraw()
            roundMayHaveEnded()
        }
    }

    /// Same device: starts the next round immediately. Networked: asks the opponent first.
    public func requestRematch() {
        guard game.isOver, phase == .playing else { return }
        guard isNetworked else { startNextRound(); return }
        guard !rematchRequestedByMe else { return }
        rematchRequestedByMe = true
        transport?.send(.rematch)
        if rematchRequestedByOpponent { startNextRound() }
    }

    public func close() {
        handshakeTimer?.cancel()
        transport?.onMessage = nil
        transport?.onDisconnect = nil
        transport?.close()
    }

    // MARK: Network

    private func receive(_ message: WireMessage) {
        guard phaseAllowsMessages else { return }
        switch message {
        case let .hello(version, nonce, name):
            // A repeat of the hello we already accepted (e.g. resent by a flaky link) is harmless.
            if phase != .handshaking, nonce == opponentNonce { return }
            guard phase == .handshaking else { return fail("Unexpected handshake from opponent.") }
            guard version == WireMessage.protocolVersion else {
                return fail("Your opponent is running a different version of the game.")
            }
            guard nonce != localNonce else { return fail("Could not decide who starts. Please reconnect.") }
            if !name.isEmpty { opponentName = name }
            opponentNonce = nonce
            localSide = localNonce > nonce ? .x : .o
            phase = .playing
            handshakeTimer?.cancel()

        case let .move(seq, coord):
            guard phase == .playing, let localSide else { return fail("Move received before the game started.") }
            guard seq == game.moves.count, game.current == localSide.other else {
                return fail("The games got out of sync.")
            }
            do {
                try game.place(at: coord)
            } catch {
                return fail("Opponent made an illegal move.")
            }
            drawOfferedByMe = false
            notice = nil
            roundMayHaveEnded()

        case .resign:
            guard let localSide, !game.isOver else { return }
            game.resign(localSide.other)
            roundMayHaveEnded()

        case .offerDraw:
            guard !game.isOver else { return }
            drawOfferedByOpponent = true

        case .acceptDraw:
            guard drawOfferedByMe, !game.isOver else { return }
            drawOfferedByMe = false
            notice = nil
            game.agreeDraw()
            roundMayHaveEnded()

        case .declineDraw:
            guard drawOfferedByMe else { return }
            drawOfferedByMe = false
            notice = "\(opponentName) declined the draw."

        case .rematch:
            guard game.isOver else { return }
            rematchRequestedByOpponent = true
            if rematchRequestedByMe { startNextRound() }
        }
    }

    private var phaseAllowsMessages: Bool {
        if case .ended = phase { false } else { true }
    }

    private func startNextRound() {
        game = Game()
        finishReported = false
        round += 1
        // Alternate who moves first. Both peers flip their own side, so they stay consistent.
        localSide = localSide?.other
        rematchRequestedByMe = false
        rematchRequestedByOpponent = false
        drawOfferedByMe = false
        drawOfferedByOpponent = false
        notice = nil
    }

    /// Updates the score and sends `.finished` the first time a round's outcome is known.
    private func roundMayHaveEnded() {
        guard let outcome = game.outcome, !finishReported else { return }
        finishReported = true
        if let winner = outcome.winner { adjustScore(for: winner, by: 1) }
        onEvent?(.finished(outcome))
    }

    private func adjustScore(for winner: Player, by delta: Int) {
        let isFirst = localSide.map { winner == $0 } ?? (winner == .x)
        if isFirst { score.first += delta } else { score.second += delta }
    }

    /// e.g. "X 2 – 1 O" or "You 2 – 1 Ana".
    public var scoreLine: String {
        let names = localSide == nil ? ("X", "O") : ("You", opponentName)
        return "\(names.0) \(score.first) – \(score.second) \(names.1)"
    }

    private func linkLost(_ reason: String) {
        guard phaseAllowsMessages else { return }
        handshakeTimer?.cancel()
        phase = .ended(reason)
    }

    private func fail(_ reason: String) {
        handshakeTimer?.cancel()
        phase = .ended(reason)
        transport?.close()
    }
}
