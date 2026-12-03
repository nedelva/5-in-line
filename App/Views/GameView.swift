import SwiftUI
import FiveCore

struct GameView: View {
    let session: GameSession
    let onLeave: () -> Void

    @State private var fitRequest = 0
    @State private var zoomIn = 0
    @State private var zoomOut = 0
    @State private var confirmResign = false
    @State private var confirmLeave = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            BoardView(session: session, fitRequest: fitRequest, zoomInRequest: zoomIn, zoomOutRequest: zoomOut)
                .overlay(alignment: .bottomTrailing) { zoomButtons }
            Divider()
            controls
        }
        #if DEBUG
        .task {
            // Demo scenes (screenshots / previews): start with the whole board in view.
            guard DemoMode.isActive else { return }
            try? await Task.sleep(for: .milliseconds(300))
            fitRequest += 1
        }
        .onChange(of: session.game.moves.count) {
            if DemoMode.autoFit { fitRequest += 1 }
        }
        #endif
        .alert("\(session.opponentName) offers a draw", isPresented: Binding(
            get: { session.drawOfferedByOpponent },
            set: { _ in }
        )) {
            Button("Accept") { session.respondToDrawOffer(accept: true) }
            Button("Decline", role: .cancel) { session.respondToDrawOffer(accept: false) }
        }
        .confirmationDialog("Resign this game?", isPresented: $confirmResign) {
            Button("Resign", role: .destructive) { session.resign() }
        }
        .confirmationDialog("Leave the game?", isPresented: $confirmLeave) {
            Button("Leave", role: .destructive, action: onLeave)
        } message: {
            if session.isNetworked { Text("This ends the match for \(session.opponentName) too.") }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                if let mark = statusMark {
                    MarkGlyph(player: mark).frame(width: 18, height: 18)
                }
                Text(statusText)
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 12) {
                if session.round > 1 || session.score != (0, 0) {
                    Text(session.scoreLine).monospacedDigit()
                }
                if let side = session.localSide, session.phase == .playing {
                    HStack(spacing: 4) {
                        Text("You play")
                        MarkGlyph(player: side).frame(width: 12, height: 12)
                    }
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if let notice = session.notice {
                Text(notice).font(.footnote).foregroundStyle(.secondary)
            }
            if session.mode == .gameCenter, case .ended = session.phase {
                Text(GameCenter.networkHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    private var statusMark: Player? {
        guard session.phase == .playing else { return nil }
        if let outcome = session.game.outcome { return outcome.winner }
        return session.game.current
    }

    private var statusText: String {
        let opponent = session.opponentName
        switch session.phase {
        case .handshaking:
            return "Connecting to \(opponent)…"
        case .ended(let reason):
            return reason
        case .playing:
            break
        }
        let game = session.game
        guard let outcome = game.outcome else {
            guard let me = session.localSide else { return "\(game.current.symbol) to move" }
            return game.current == me ? "Your move" : "\(opponent) is thinking…"
        }
        guard let me = session.localSide else {
            switch outcome {
            case .win(let p, _): return "\(p.symbol) wins!"
            case .resigned(let loser): return "\(loser.symbol) resigned. \(loser.other.symbol) wins!"
            case .draw: return "Draw agreed"
            }
        }
        switch outcome {
        case .win(let p, _): return p == me ? "You win!" : "\(opponent) wins"
        case .resigned(let loser): return loser == me ? "You resigned" : "\(opponent) resigned. You win!"
        case .draw: return "Draw agreed"
        }
    }

    // MARK: Controls

    private var zoomButtons: some View {
        VStack(spacing: 0) {
            Button { zoomIn += 1 } label: { Image(systemName: "plus").frame(width: 32, height: 32) }
                .keyboardShortcut("=", modifiers: .command)
                .accessibilityLabel("Zoom in")
            Divider().frame(width: 32)
            Button { zoomOut += 1 } label: { Image(systemName: "minus").frame(width: 32, height: 32) }
                .keyboardShortcut("-", modifiers: .command)
                .accessibilityLabel("Zoom out")
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding(12)
    }

    /// Uses full labels when they fit, otherwise drops titles (iPhone in portrait), so labels never wrap.
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            controlRow(compactNav: false, compactActions: false)
            controlRow(compactNav: true, compactActions: false)
            controlRow(compactNav: true, compactActions: true)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func controlRow(compactNav: Bool, compactActions: Bool) -> some View {
        HStack(spacing: 12) {
            Button { if gameInProgress { confirmLeave = true } else { onLeave() } } label: {
                ControlLabel(title: "Leave", icon: "xmark", iconOnly: compactNav)
            }
            Button { fitRequest += 1 } label: {
                ControlLabel(title: "Fit", icon: "arrow.up.left.and.arrow.down.right", iconOnly: compactNav)
            }
            .keyboardShortcut("0", modifiers: .command)
            Spacer(minLength: 0)
            if session.game.isOver, session.phase == .playing {
                rematchButton
            } else if session.phase == .playing {
                if session.canUndo {
                    Button { session.undo() } label: {
                        ControlLabel(title: "Undo", icon: "arrow.uturn.backward", iconOnly: compactActions)
                    }
                }
                Button { session.offerDraw() } label: {
                    ControlLabel(title: "Draw", icon: "equal.circle", iconOnly: compactActions)
                }
                .disabled(session.drawOfferedByMe || session.game.moves.isEmpty)
                Button(role: .destructive) { confirmResign = true } label: {
                    ControlLabel(title: "Resign", icon: "flag", iconOnly: compactActions)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Leaving now would abandon a live game, so ask first.
    private var gameInProgress: Bool {
        session.phase == .playing && !session.game.isOver && !session.game.moves.isEmpty
    }

    @ViewBuilder private var rematchButton: some View {
        if session.isNetworked {
            if session.rematchRequestedByMe {
                Text("Waiting for \(session.opponentName)…").foregroundStyle(.secondary)
            } else {
                Button { session.requestRematch() } label: {
                    Label(session.rematchRequestedByOpponent ? "Accept rematch" : "Rematch",
                          systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            Button { session.requestRematch() } label: { Label("Play again", systemImage: "arrow.clockwise") }
                .buttonStyle(.borderedProminent)
        }
    }
}

/// A button label that can drop its title when space is short (the title stays as the accessibility label).
private struct ControlLabel: View {
    let title: String
    let icon: String
    let iconOnly: Bool

    var body: some View {
        if iconOnly {
            Label(title, systemImage: icon).labelStyle(.iconOnly)
        } else {
            Label(title, systemImage: icon).labelStyle(.titleAndIcon)
        }
    }
}

/// Small X / O glyph matching the board's marks.
struct MarkGlyph: View {
    let player: Player

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2 * 0.8
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let width = max(1.5, r * 0.35)
            switch player {
            case .x:
                var p = Path()
                p.move(to: CGPoint(x: c.x - r, y: c.y - r)); p.addLine(to: CGPoint(x: c.x + r, y: c.y + r))
                p.move(to: CGPoint(x: c.x + r, y: c.y - r)); p.addLine(to: CGPoint(x: c.x - r, y: c.y + r))
                context.stroke(p, with: .color(Palette.x), style: StrokeStyle(lineWidth: width, lineCap: .round))
            case .o:
                context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                               with: .color(Palette.o), lineWidth: width)
            }
        }
        .accessibilityLabel(player.symbol)
    }
}
