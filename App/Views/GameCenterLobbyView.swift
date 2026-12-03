import SwiftUI

/// Matchmaking screen. A found match is picked up by `ContentView`, which starts the game,
/// so invitations accepted from outside this screen work too.
struct GameCenterLobbyView: View {
    @Environment(GameCenter.self) private var gameCenter

    var body: some View {
        Form {
            Section {
                switch gameCenter.auth {
                case .unknown, .signingIn:
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Signing in to Game Center…")
                    }
                case .signedIn(let name):
                    Label("Signed in as \(name)", systemImage: "checkmark.circle")
                case .unavailable(let message):
                    Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }

            Section {
                if gameCenter.isSearching {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Finding an opponent…")
                        Spacer()
                        Button("Cancel") { gameCenter.cancelSearch() }
                    }
                } else {
                    Button {
                        gameCenter.findRandomOpponent()
                    } label: {
                        Label("Quick match", systemImage: "bolt")
                    }
                }
                Button {
                    gameCenter.showMatchmaker()
                } label: {
                    Label("Invite a friend", systemImage: "person.badge.plus")
                }
                .disabled(gameCenter.isSearching)
            } footer: {
                Text("Play in real time against anyone signed in to Game Center, over the internet.")
            }
            .disabled(!gameCenter.isSignedIn)

            Section {
                Button {
                    gameCenter.showDashboard()
                } label: {
                    Label("Leaderboards & Achievements", systemImage: "trophy")
                }
            } footer: {
                Text("Achievements count in nearby and online games. Leaderboards rank online wins.")
            }
            .disabled(!gameCenter.isSignedIn)

            if let error = gameCenter.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                } footer: {
                    Text(GameCenter.networkHint)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Game Center")
        .onDisappear {
            if gameCenter.isSearching { gameCenter.cancelSearch() }
        }
    }
}
