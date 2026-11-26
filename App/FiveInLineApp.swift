import SwiftUI
import FiveCore

@main
struct FiveInLineApp: App {
    @State private var gameCenter = GameCenter()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(gameCenter)
                #if os(macOS)
                .frame(minWidth: 480, minHeight: 560)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 720, height: 820)
        #endif
    }
}

struct ContentView: View {
    @Environment(GameCenter.self) private var gameCenter
    @State private var session: GameSession? = Self.initialSession()

    private static func initialSession() -> GameSession? {
        #if DEBUG
        return DemoMode.makeSession()
        #else
        return nil
        #endif
    }

    private var isDemo: Bool {
        #if DEBUG
        DemoMode.isActive
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if let session {
                GameView(session: session) {
                    session.close()
                    self.session = nil
                }
                .id(session.id)
            } else {
                MenuView { begin($0) }
            }
        }
        .task { if !isDemo { gameCenter.authenticate() } }
        .onChange(of: gameCenter.matched != nil) { _, hasMatch in
            guard hasMatch, let transport = gameCenter.matched else { return }
            gameCenter.matched = nil
            if session == nil {
                begin(GameSession(mode: .gameCenter, transport: transport, localName: localPlayerName))
            } else {
                // Already playing; don't hijack the current game.
                transport.close()
            }
        }
    }

    /// Starts showing a game, with achievements and leaderboards tracking it.
    private func begin(_ newSession: GameSession) {
        GameCenterProgress.shared.track(newSession)
        session = newSession
    }

    private var localPlayerName: String {
        if case .signedIn(let name) = gameCenter.auth { name } else { "Player" }
    }
}
