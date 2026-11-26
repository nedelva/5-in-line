import Foundation
@preconcurrency import GameKit
import Observation
import FiveCore

/// Game Center sign-in and real-time two-player matchmaking.
@MainActor
@Observable
final class GameCenter: NSObject {
    enum Auth: Equatable {
        case unknown
        case signingIn
        case signedIn(name: String)
        case unavailable(String)
    }

    private(set) var auth: Auth = .unknown
    private(set) var isSearching = false
    var errorMessage: String?
    /// Set when a match with one opponent is ready; the UI turns this into a `GameSession`.
    var matched: GameCenterTransport?

    @ObservationIgnored private var listenerRegistered = false

    var isSignedIn: Bool { if case .signedIn = auth { true } else { false } }

    func authenticate() {
        guard auth == .unknown else { return }
        auth = .signingIn
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, error in
            onMain {
                guard let self else { return }
                if let viewController {
                    Presenter.present(viewController)
                    return
                }
                let player = GKLocalPlayer.local
                if player.isAuthenticated {
                    self.auth = .signedIn(name: player.displayName)
                    Task { await GameCenterProgress.shared.syncOnlineWins() }
                    if !self.listenerRegistered {
                        player.register(self)
                        self.listenerRegistered = true
                    }
                } else {
                    self.auth = .unavailable(error?.localizedDescription ?? "Sign in to Game Center in Settings to play online.")
                }
            }
        }
    }

    private static func twoPlayerRequest() -> GKMatchRequest {
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        return request
    }

    /// Automatch with any available player.
    func findRandomOpponent() {
        guard isSignedIn, !isSearching else { return }
        isSearching = true
        errorMessage = nil
        GKMatchmaker.shared().findMatch(for: Self.twoPlayerRequest()) { [weak self] match, error in
            onMain {
                guard let self else { return }
                self.isSearching = false
                if let match {
                    self.matched = GameCenterTransport(match: match)
                } else if let error, (error as? GKError)?.code != .cancelled {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func cancelSearch() {
        GKMatchmaker.shared().cancel()
        isSearching = false
    }

    /// Game Center's dashboard with this game's leaderboards and achievements.
    func showDashboard() {
        guard isSignedIn else { return }
        GKAccessPoint.shared.trigger(state: .dashboard) {}
    }

    /// Game Center's own screen: invite friends or automatch.
    func showMatchmaker() {
        guard isSignedIn, let controller = GKMatchmakerViewController(matchRequest: Self.twoPlayerRequest()) else { return }
        present(controller)
    }

    private func present(_ controller: GKMatchmakerViewController) {
        controller.matchmakerDelegate = self
        Presenter.present(controller)
    }
}

extension GameCenter: GKMatchmakerViewControllerDelegate {
    nonisolated func matchmakerViewControllerWasCancelled(_ viewController: GKMatchmakerViewController) {
        onMain { Presenter.dismiss(viewController) }
    }

    nonisolated func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFailWithError error: Error) {
        onMain {
            Presenter.dismiss(viewController)
            self.errorMessage = error.localizedDescription
        }
    }

    nonisolated func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFind match: GKMatch) {
        onMain {
            Presenter.dismiss(viewController)
            self.matched = GameCenterTransport(match: match)
        }
    }
}

extension GameCenter: GKLocalPlayerListener {
    /// A friend's invitation was accepted (from a notification or the Game Center UI).
    nonisolated func player(_ player: GKPlayer, didAccept invite: GKInvite) {
        onMain {
            guard self.matched == nil, let controller = GKMatchmakerViewController(invite: invite) else { return }
            self.present(controller)
        }
    }
}

/// The game link over a real-time `GKMatch` with one opponent.
@MainActor
final class GameCenterTransport: BufferedTransport, GameTransport {
    let match: GKMatch
    /// Messages sent before the opponent finished connecting.
    private var outbox: [Data] = []
    private var delegateProxy: MatchDelegateProxy?

    init(match: GKMatch) {
        self.match = match
        super.init()
        let proxy = MatchDelegateProxy(owner: self)
        delegateProxy = proxy
        match.delegate = proxy
    }

    var opponentName: String { match.players.first?.displayName ?? "Opponent" }

    private var isReady: Bool { match.expectedPlayerCount == 0 && !match.players.isEmpty }

    func send(_ message: WireMessage) {
        guard !isClosed, let data = encode(message) else { return }
        if isReady { transmit(data) } else { outbox.append(data) }
    }

    private func transmit(_ data: Data) {
        do {
            try match.sendData(toAllPlayers: data, with: .reliable)
        } catch {
            reportDisconnect("Lost connection to \(opponentName).")
        }
    }

    fileprivate func playerChanged(_ player: GKPlayer, connected: Bool) {
        if connected {
            guard isReady else { return }
            let pending = outbox
            outbox.removeAll()
            pending.forEach(transmit)
        } else {
            reportDisconnect("\(player.displayName) left the game.")
        }
    }

    fileprivate func failed(_ error: Error?) {
        reportDisconnect(error?.localizedDescription ?? "The Game Center match ended.")
    }

    func close() {
        markClosed()
        match.delegate = nil
        match.disconnect()
        delegateProxy = nil
    }
}

/// GKMatch callbacks are not guaranteed on the main thread; this forwards them there.
private final class MatchDelegateProxy: NSObject, GKMatchDelegate, @unchecked Sendable {
    weak var owner: GameCenterTransport?

    @MainActor init(owner: GameCenterTransport) {
        self.owner = owner
    }

    func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        onMain { [weak self] in self?.owner?.deliver(data) }
    }

    func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        let connected = state == .connected
        onMain { [weak self] in self?.owner?.playerChanged(player, connected: connected) }
    }

    func match(_ match: GKMatch, didFailWithError error: Error?) {
        onMain { [weak self] in self?.owner?.failed(error) }
    }
}
