import SwiftUI
import FiveCore

struct MenuView: View {
    let onStart: (GameSession) -> Void

    @AppStorage("playerName") private var playerName = MenuView.defaultName
    @Environment(GameCenter.self) private var gameCenter

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            ForEach(0..<5) { i in MarkGlyph(player: i.isMultiple(of: 2) ? .x : .o).frame(width: 22, height: 22) }
                        }
                        Text("Take turns placing X and O on a board that grows as you play. Line up **exactly five** in a row — across, down or diagonally — to win. Six or more doesn't count.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Your name") {
                    TextField("Name", text: $playerName)
                        .textContentType(.name)
                }

                Section("Play") {
                    Button {
                        onStart(GameSession(sameDevice: ()))
                    } label: {
                        Label("Same device", systemImage: "person.2")
                    }
                    NavigationLink {
                        NearbyLobbyView(playerName: playerName, onStart: onStart)
                    } label: {
                        Label("Nearby (WiFi / Bluetooth)", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    NavigationLink {
                        GameCenterLobbyView()
                    } label: {
                        Label("Online (Game Center)", systemImage: "gamecontroller")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Five in Line")
        }
    }

    static var defaultName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Player"
        #else
        UIDevice.current.name
        #endif
    }
}
