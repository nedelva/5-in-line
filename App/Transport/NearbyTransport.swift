import Foundation
@preconcurrency import MultipeerConnectivity
import Observation
import FiveCore

/// Finds nearby players and connects to one of them. MultipeerConnectivity picks the link on its
/// own: the shared WiFi network, peer-to-peer WiFi or Bluetooth.
///
/// Every device both advertises and browses, so either player can invite the other.
@MainActor
@Observable
final class NearbyLobby: NSObject {
    static let serviceType = "five-inline" // must match NSBonjourServices in Info.plist

    struct Invitation: Identifiable {
        let id = UUID()
        let peer: MCPeerID
        fileprivate let respond: (Bool, MCSession?) -> Void
    }

    enum State: Equatable {
        case idle
        case searching
        case connecting(String)
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var peers: [MCPeerID] = []
    private(set) var invitation: Invitation?
    /// Set when a session with one opponent is up; the UI turns this into a `GameSession`.
    private(set) var connected: NearbyTransport?

    @ObservationIgnored private let me: MCPeerID
    @ObservationIgnored private var session: MCSession?
    @ObservationIgnored private var advertiser: MCNearbyServiceAdvertiser?
    @ObservationIgnored private var browser: MCNearbyServiceBrowser?
    /// Data that raced ahead of the `.connected` callback.
    @ObservationIgnored private var early: [(MCPeerID, Data)] = []

    init(displayName: String) {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        // MCPeerID display names are limited to 63 bytes of UTF-8.
        var name = trimmed.isEmpty ? "Player" : trimmed
        while name.utf8.count > 63 { name.removeLast() }
        me = MCPeerID(displayName: name)
        super.init()
    }

    func start() {
        stop()
        let session = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        self.session = session

        let advertiser = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: nil, serviceType: Self.serviceType)
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        self.advertiser = advertiser

        let browser = MCNearbyServiceBrowser(peer: me, serviceType: Self.serviceType)
        browser.delegate = self
        browser.startBrowsingForPeers()
        self.browser = browser

        peers = []
        early = []
        connected = nil
        state = .searching
    }

    /// Stops discovery. Leaves an established game session alone.
    func stopDiscovery() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        advertiser = nil
        browser = nil
    }

    func stop() {
        stopDiscovery()
        if connected == nil { session?.disconnect() }
        session = nil
        invitation = nil
        state = .idle
    }

    func invite(_ peer: MCPeerID) {
        guard let session, let browser, connected == nil else { return }
        state = .connecting(peer.displayName)
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 30)
    }

    func respond(to invitation: Invitation, accept: Bool) {
        self.invitation = nil
        if accept, let session {
            state = .connecting(invitation.peer.displayName)
            invitation.respond(true, session)
        } else {
            invitation.respond(false, nil)
        }
    }

    // MARK: Delegate events, already on the main actor

    fileprivate func found(_ peer: MCPeerID) {
        guard peer != me, !peers.contains(peer) else { return }
        peers.append(peer)
    }

    fileprivate func lost(_ peer: MCPeerID) {
        peers.removeAll { $0 == peer }
    }

    fileprivate func received(_ invite: Invitation) {
        // Busy: already connecting, connected or showing another invite.
        let isConnecting = if case .connecting = state { true } else { false }
        guard connected == nil, invitation == nil, !isConnecting, session != nil else {
            invite.respond(false, nil)
            return
        }
        invitation = invite
    }

    fileprivate func peer(_ peer: MCPeerID, didChange newState: MCSessionState, in session: MCSession) {
        guard session === self.session else { return }
        switch newState {
        case .connected:
            if connected == nil {
                stopDiscovery()
                let transport = NearbyTransport(session: session, peer: peer, lobby: self)
                connected = transport
                state = .idle
                for (from, data) in early where from == peer { transport.deliver(data) }
                early = []
            } else {
                // Only two players per game.
                session.cancelConnectPeer(peer)
            }
        case .notConnected:
            if let connected, connected.peer == peer {
                connected.peerDisconnected()
            } else if case .connecting(let name) = state, name == peer.displayName {
                // The session stays usable, so the player can simply try again.
                state = .failed("Could not connect to \(name).")
            }
        case .connecting:
            break
        @unknown default:
            break
        }
    }

    fileprivate func received(_ data: Data, from peer: MCPeerID) {
        guard session != nil else { return }
        if let connected {
            if connected.peer == peer { connected.deliver(data) }
        } else {
            early.append((peer, data))
        }
    }

    /// Called by the transport when the game is over and the link is closed.
    fileprivate func gameClosed() {
        connected = nil
        session = nil
        early = []
        state = .idle
    }

    fileprivate func discoveryFailed(_ error: Error) {
        state = .failed("Nearby play is unavailable: \(error.localizedDescription)")
    }
}

/// The game link once a nearby peer has connected.
@MainActor
final class NearbyTransport: BufferedTransport, GameTransport {
    let session: MCSession
    let peer: MCPeerID
    /// The lobby is the session's delegate and routes incoming data here, so keep it alive
    /// for the duration of the game. Released in `close()`.
    private var lobby: NearbyLobby?

    init(session: MCSession, peer: MCPeerID, lobby: NearbyLobby) {
        self.session = session
        self.peer = peer
        self.lobby = lobby
    }

    var opponentName: String { peer.displayName }

    func send(_ message: WireMessage) {
        guard !isClosed, let data = encode(message) else { return }
        do {
            try session.send(data, toPeers: [peer], with: .reliable)
        } catch {
            reportDisconnect("Lost connection to \(peer.displayName).")
        }
    }

    func peerDisconnected() {
        reportDisconnect("\(peer.displayName) disconnected.")
    }

    func close() {
        markClosed()
        session.disconnect()
        lobby?.gameClosed()
        lobby = nil
    }
}

// MARK: - Framework delegates (called on background queues; hop to the main actor)

extension NearbyLobby: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        onMain { self.peer(peerID, didChange: state, in: session) }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        onMain { self.received(data, from: peerID) }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension NearbyLobby: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        onMain {
            self.received(Invitation(peer: peerID, respond: invitationHandler))
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        onMain { self.discoveryFailed(error) }
    }
}

extension NearbyLobby: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        onMain { self.found(peerID) }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        onMain { self.lost(peerID) }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        onMain { self.discoveryFailed(error) }
    }
}
