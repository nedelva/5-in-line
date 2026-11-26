#if DEBUG
import Foundation
import FiveCore

/// Debug-only scripted scenes for App Store screenshots and preview recordings.
/// Launch with `-demo <scene>`, e.g. `xcrun simctl launch booted com.nedelva.FiveInLine -demo win`.
@MainActor
enum DemoMode {
    enum Scene: String {
        /// Menu screen, without the Game Center sign-in prompt.
        case menu
        /// Same device, the full game just won.
        case win
        /// Same device, mid-game.
        case midgame
        /// Same device, six in a row that doesn't win; play continues.
        case overline
        /// Networked look: you (X) against "Ana" on a nearby device.
        case versus
        /// Same device, plays the full game move by move (for preview videos).
        case autoplay
    }

    static let scene: Scene? = UserDefaults.standard.string(forKey: "demo").flatMap(Scene.init(rawValue:))
    static var isActive: Bool { scene != nil }
    /// In demo scenes the board refits after every move, so the growth is visible.
    static var autoFit: Bool { scene == .autoplay }

    /// X wins on the last move with exactly five across row y = -1.
    static let mainGame: [Coord] = [
        (0, 0), (1, 0), (-1, 1), (1, 1), (1, -1), (-2, 2), (0, 1), (1, 2), (1, 3), (2, 1),
        (0, -1), (0, 2), (0, -2), (0, -3), (2, -2), (3, -3), (-1, -1), (2, 0), (-2, -1), (2, -1),
        (-3, -1),
    ].map { Coord($0.0, $0.1) }

    /// The last X move makes six in a row across y = 0: not a win, O to move.
    static let overlineGame: [Coord] = [
        (0, 0), (0, 1), (1, 0), (1, -1), (2, 0), (2, 1), (4, 0), (5, 1), (5, 0), (4, -1), (3, 0),
    ].map { Coord($0.0, $0.1) }

    /// Builds the session for the scene, or nil for the menu.
    static func makeSession() -> GameSession? {
        guard let scene else { return nil }
        switch scene {
        case .menu:
            return nil
        case .win:
            return sameDevice(playing: mainGame)
        case .midgame:
            return sameDevice(playing: Array(mainGame.prefix(16)))
        case .overline:
            return sameDevice(playing: overlineGame)
        case .versus:
            let opponent = DemoOpponent()
            let session = GameSession(mode: .nearby, transport: opponent, localName: "You")
            for (i, move) in mainGame.prefix(12).enumerated() {
                if i.isMultiple(of: 2) { session.place(at: move) } else { opponent.play(seq: i, move) }
            }
            return session
        case .autoplay:
            let session = GameSession(sameDevice: ())
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                for move in mainGame {
                    session.place(at: move)
                    try? await Task.sleep(for: .milliseconds(850))
                }
            }
            return session
        }
    }

    private static func sameDevice(playing moves: [Coord]) -> GameSession {
        let session = GameSession(sameDevice: ())
        moves.forEach(session.place(at:))
        return session
    }
}

/// A pretend nearby opponent. It answers the handshake so that this device plays X.
@MainActor
final class DemoOpponent: BufferedTransport, GameTransport {
    let opponentName = "Ana"

    func send(_ message: WireMessage) {
        if case .hello = message {
            deliver(try! WireMessage.hello(version: WireMessage.protocolVersion, nonce: 0, name: opponentName).encoded())
        }
    }

    func play(seq: Int, _ coord: Coord) {
        deliver(try! WireMessage.move(seq: seq, coord: coord).encoded())
    }

    func close() { markClosed() }
}
#endif
