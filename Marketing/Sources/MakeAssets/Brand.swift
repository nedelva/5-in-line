import SwiftUI
import FiveCore

/// Shared look for all store artwork. Mark colours match the app's board (App/Views/BoardView.swift).
enum Brand {
    // Night background used behind store art.
    static let nightTop = Color(red: 0.11, green: 0.16, blue: 0.29)
    static let nightBottom = Color(red: 0.05, green: 0.08, blue: 0.16)
    static let nightGrid = Color.white.opacity(0.07)

    // Marks on the night background (brighter than in-app so they glow on dark).
    static let xNight = Color(red: 0.36, green: 0.62, blue: 1.0)
    static let oNight = Color(red: 1.0, green: 0.45, blue: 0.38)

    // In-app paper look.
    static let xPaper = Color(red: 0.15, green: 0.40, blue: 0.85)
    static let oPaper = Color(red: 0.86, green: 0.27, blue: 0.22)
    static let paper = Color(red: 0.98, green: 0.96, blue: 0.90)
    static let paperGrid = Color.black.opacity(0.18)
    static let lastMove = Color.yellow.opacity(0.28)

    static let caption = Color.white
    static let subcaption = Color.white.opacity(0.72)

    static var nightGradient: LinearGradient {
        LinearGradient(colors: [nightTop, nightBottom], startPoint: .top, endPoint: .bottom)
    }

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    static func body(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
}

/// The scripted game used across the artwork. Mirrors `DemoMode.mainGame` in the app, so the
/// art shows the same position as the screenshots: X wins with exactly five across y = -1.
enum Scripted {
    static let moves: [Coord] = [
        (0, 0), (1, 0), (-1, 1), (1, 1), (1, -1), (-2, 2), (0, 1), (1, 2), (1, 3), (2, 1),
        (0, -1), (0, 2), (0, -2), (0, -3), (2, -2), (3, -3), (-1, -1), (2, 0), (-2, -1), (2, -1),
        (-3, -1),
    ].map { Coord($0.0, $0.1) }

    static func game(_ count: Int = moves.count) -> Game {
        var game = Game()
        for move in moves.prefix(count) { try! game.place(at: move) }
        return game
    }
}

/// Draws a board like the app does, positioned freely for artwork.
struct BoardArt: View {
    enum Style { case paper, night }

    var game: Game
    var cell: CGFloat
    /// Board coordinate (may be fractional) shown at the centre of the view.
    var focus: CGPoint = .zero
    var style: Style = .paper
    var showLastMove = true
    var markScale: CGFloat = 1
    /// Fades marks out towards the edges (for backgrounds).
    var vignette = false

    var body: some View {
        Canvas { context, size in
            let origin = CGPoint(x: size.width / 2 - focus.x * cell, y: size.height / 2 - focus.y * cell)
            func center(_ c: Coord) -> CGPoint {
                CGPoint(x: origin.x + CGFloat(c.x) * cell, y: origin.y + CGFloat(c.y) * cell)
            }

            // Grid across the whole canvas.
            var grid = Path()
            let firstX = origin.x - cell / 2 - (((origin.x - cell / 2) / cell).rounded(.down) + 1) * cell
            var x = firstX
            while x <= size.width + cell { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)); x += cell }
            let firstY = origin.y - cell / 2 - (((origin.y - cell / 2) / cell).rounded(.down) + 1) * cell
            var y = firstY
            while y <= size.height + cell { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)); y += cell }
            context.stroke(grid, with: .color(style == .paper ? Brand.paperGrid : Brand.nightGrid),
                           lineWidth: max(1, cell * 0.022))

            if showLastMove, let last = game.lastMove {
                let p = center(last)
                context.fill(Path(CGRect(x: p.x - cell / 2, y: p.y - cell / 2, width: cell, height: cell)),
                             with: .color(style == .paper ? Brand.lastMove : Color.white.opacity(0.08)))
            }

            let xColor = style == .paper ? Brand.xPaper : Brand.xNight
            let oColor = style == .paper ? Brand.oPaper : Brand.oNight
            let maxDistance = hypot(size.width, size.height) / 2

            // Winning stroke underneath the marks.
            if case .win(let winner, let line)? = game.outcome, let a = line.first, let b = line.last {
                var path = Path()
                path.move(to: center(a)); path.addLine(to: center(b))
                let color = winner == .x ? xColor : oColor
                context.stroke(path, with: .color(color.opacity(style == .paper ? 0.45 : 0.35)),
                               style: StrokeStyle(lineWidth: cell * 0.35, lineCap: .round))
            }

            for (c, player) in game.board.cells {
                let p = center(c)
                var ctx = context
                if vignette {
                    let d = hypot(p.x - size.width / 2, p.y - size.height / 2) / maxDistance
                    ctx.opacity = max(0, 1 - d * 1.1)
                }
                MarkPainter.draw(player, at: p, radius: cell * 0.3 * markScale, lineWidth: cell * 0.1 * markScale,
                                 color: player == .x ? xColor : oColor, in: &ctx)
            }
        }
    }
}

enum MarkPainter {
    static func draw(_ player: Player, at p: CGPoint, radius r: CGFloat, lineWidth: CGFloat, color: Color,
                     in context: inout GraphicsContext) {
        switch player {
        case .x:
            var path = Path()
            path.move(to: CGPoint(x: p.x - r, y: p.y - r)); path.addLine(to: CGPoint(x: p.x + r, y: p.y + r))
            path.move(to: CGPoint(x: p.x + r, y: p.y - r)); path.addLine(to: CGPoint(x: p.x - r, y: p.y + r))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        case .o:
            context.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                           with: .color(color), lineWidth: lineWidth)
        }
    }
}

/// A row of marks, e.g. the brand's "five in line".
struct MarkRow: View {
    var marks: [Player]
    var size: CGFloat
    var spacing: CGFloat
    var strike = true

    var body: some View {
        Canvas { context, canvasSize in
            let step = size + spacing
            let total = step * CGFloat(marks.count) - spacing
            let startX = (canvasSize.width - total) / 2 + size / 2
            let y = canvasSize.height / 2
            if strike {
                var path = Path()
                path.move(to: CGPoint(x: startX, y: y))
                path.addLine(to: CGPoint(x: startX + step * CGFloat(marks.count - 1), y: y))
                context.stroke(path, with: .color(Brand.xNight.opacity(0.35)),
                               style: StrokeStyle(lineWidth: size * 0.55, lineCap: .round))
            }
            for (i, m) in marks.enumerated() {
                MarkPainter.draw(m, at: CGPoint(x: startX + step * CGFloat(i), y: y), radius: size * 0.36,
                                 lineWidth: size * 0.13, color: m == .x ? Brand.xNight : Brand.oNight, in: &context)
            }
        }
        .frame(width: (size + spacing) * CGFloat(marks.count) - spacing + size * 0.6, height: size * 1.2)
    }
}
