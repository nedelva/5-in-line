import SwiftUI
import FiveCore

struct NearbyLobbyView: View {
    let playerName: String
    let onStart: (GameSession) -> Void

    @State private var lobby: NearbyLobby?

    var body: some View {
        Form {
            if let lobby {
                content(lobby)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Nearby")
        .onAppear {
            guard lobby == nil else { return }
            let lobby = NearbyLobby(displayName: playerName)
            lobby.start()
            self.lobby = lobby
        }
        .onDisappear {
            // Leaving the lobby without starting a game: stop advertising.
            if let lobby, lobby.connected == nil { lobby.stop() }
        }
        .onChange(of: lobby?.connected != nil) { _, isConnected in
            guard isConnected, let transport = lobby?.connected else { return }
            onStart(GameSession(mode: .nearby, transport: transport, localName: playerName))
        }
        .alert(
            "\(lobby?.invitation?.peer.displayName ?? "Someone") wants to play",
            isPresented: Binding(get: { lobby?.invitation != nil }, set: { _ in })
        ) {
            Button("Play") { respond(true) }
            Button("Decline", role: .cancel) { respond(false) }
        }
    }

    private func respond(_ accept: Bool) {
        guard let lobby, let invitation = lobby.invitation else { return }
        lobby.respond(to: invitation, accept: accept)
    }

    @ViewBuilder
    private func content(_ lobby: NearbyLobby) -> some View {
        Section {
            switch lobby.state {
            case .idle, .searching:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Looking for players nearby…")
                }
            case .connecting(let name):
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Connecting to \(name)…")
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        } footer: {
            Text("Ask your opponent to open Nearby on their iPhone, iPad or Mac. You're visible as “\(playerName)”. Devices connect over the same WiFi network, directly over WiFi, or over Bluetooth.")
        }

        Section("Players") {
            if lobby.peers.isEmpty {
                Text("No one yet").foregroundStyle(.secondary)
            }
            ForEach(lobby.peers, id: \.self) { peer in
                Button {
                    lobby.invite(peer)
                } label: {
                    HStack {
                        Label(peer.displayName, systemImage: "person.crop.circle")
                        Spacer()
                        Text("Invite").foregroundStyle(.tint)
                    }
                }
                .disabled(isConnecting(lobby))
            }
        }
    }

    private func isConnecting(_ lobby: NearbyLobby) -> Bool {
        if case .connecting = lobby.state { true } else { false }
    }
}
