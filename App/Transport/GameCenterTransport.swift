import Foundation
@preconcurrency import GameKit
import Observation
import os
import FiveCore

private let log = Logger(subsystem: "com.nedelva.FiveInLine", category: "GameCenter")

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

    /// Shown under online connection errors. Real-time matches connect the devices directly,
    /// which many public networks block.
    static let networkHint = "Some public Wi-Fi networks block online play. Try mobile data."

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
            // Attach the delegate before hopping threads so no connection event is missed.
            let proxy = match.map(MatchDelegateProxy.attach)
            if let match { GKMatchmaker.shared().finishMatchmaking(for: match) }
            onMain {
                guard let self else { return }
                self.isSearching = false
                if let match, let proxy {
                    self.matched = GameCenterTransport(match: match, proxy: proxy)
                } else if let error, (error as? GKError)?.code != .cancelled {
                    log.error("findMatch failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public) \(error.localizedDescription, privacy: .public)")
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
        log.error("Matchmaker failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public) \(error.localizedDescription, privacy: .public)")
        onMain {
            Presenter.dismiss(viewController)
            self.errorMessage = error.localizedDescription
        }
    }

    nonisolated func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFind match: GKMatch) {
        let proxy = MatchDelegateProxy.attach(to: match)
        onMain {
            Presenter.dismiss(viewController)
            guard self.matched == nil else {
                // A second match while one is still being picked up; keep the first.
                match.disconnect()
                return
            }
            self.matched = GameCenterTransport(match: match, proxy: proxy)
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
    private var proxy: MatchDelegateProxy?
    /// Data arrived from the opponent, so the link is up whatever `expectedPlayerCount` says.
    private var heardFromPeer = false

    /// `proxy` must already be the match's delegate (see `MatchDelegateProxy.attach`), so that
    /// events which arrived before this object existed are replayed rather than lost.
    init(match: GKMatch, proxy: MatchDelegateProxy) {
        self.match = match
        self.proxy = proxy
        super.init()
        log.info("Match ready: players=\(match.players.count, privacy: .public) expected=\(match.expectedPlayerCount, privacy: .public)")
        proxy.attach(owner: self)
    }

    var opponentName: String { match.players.first?.displayName ?? "Opponent" }

    private var isReady: Bool {
        heardFromPeer || (match.expectedPlayerCount == 0 && !match.players.isEmpty)
    }

    func send(_ message: WireMessage) {
        guard !isClosed, let data = encode(message) else { return }
        if isReady { transmit(data) } else { outbox.append(data) }
    }

    private func transmit(_ data: Data) {
        do {
            try match.sendData(toAllPlayers: data, with: .reliable)
        } catch {
            log.error("sendData failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public) \(error.localizedDescription, privacy: .public)")
            reportDisconnect("Couldn't send to \(opponentName): \(error.localizedDescription)")
        }
    }

    fileprivate func flushIfReady() {
        guard isReady, !outbox.isEmpty else { return }
        let pending = outbox
        outbox.removeAll()
        pending.forEach(transmit)
    }

    fileprivate func handle(_ event: MatchDelegateProxy.Event) {
        guard !isClosed else { return }
        switch event {
        case .data(let data):
            heardFromPeer = true
            flushIfReady()
            deliver(data)
        case .state(let player, let state):
            log.info("Peer state=\(state.rawValue, privacy: .public) expected=\(self.match.expectedPlayerCount, privacy: .public)")
            switch state {
            case .connected: flushIfReady()
            case .disconnected: reportDisconnect("\(player.displayName) left the game.")
            default: break // .unknown is transient; wait for a definite state.
            }
        case .failed(let error):
            log.error("Match failed: \(error.map { "\(($0 as NSError).domain) \(($0 as NSError).code) \($0.localizedDescription)" } ?? "no error", privacy: .public)")
            reportDisconnect(error.map { "Game Center: \($0.localizedDescription)" } ?? "The Game Center match ended.")
        }
    }

    func close() {
        markClosed()
        match.delegate = nil
        match.disconnect()
        proxy = nil
    }
}

/// The match's delegate. GKMatch calls it on arbitrary threads, possibly before the transport
/// exists, so events are forwarded to the main actor in order and held until an owner attaches.
final class MatchDelegateProxy: NSObject, GKMatchDelegate, @unchecked Sendable {
    enum Event {
        case data(Data)
        case state(GKPlayer, GKPlayerConnectionState)
        case failed(Error?)
    }

    // Touched only on the main actor.
    private weak var owner: GameCenterTransport?
    private var pending: [Event] = []

    /// Creates a proxy and makes it the match's delegate. Call straight from the GameKit callback.
    static func attach(to match: GKMatch) -> MatchDelegateProxy {
        let proxy = MatchDelegateProxy()
        match.delegate = proxy
        return proxy
    }

    @MainActor fileprivate func attach(owner: GameCenterTransport) {
        self.owner = owner
        let queued = pending
        pending.removeAll()
        queued.forEach(owner.handle)
        owner.flushIfReady() // already connected before any event reached us
    }

    private func forward(_ event: Event) {
        onMain { [self] in
            if let owner { owner.handle(event) } else { pending.append(event) }
        }
    }

    func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        forward(.data(data))
    }

    func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        forward(.state(player, state))
    }

    func match(_ match: GKMatch, didFailWithError error: Error?) {
        forward(.failed(error))
    }

    func match(_ match: GKMatch, shouldReinviteDisconnectedPlayer player: GKPlayer) -> Bool { false }
}
