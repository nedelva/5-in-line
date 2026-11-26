import SwiftUI
import FiveCore

/// The growing board. The drawn grid always spans the occupied area plus a margin, so it
/// extends in whichever direction the players build. Drag to pan, pinch to zoom, tap to play.
struct BoardView: View {
    let session: GameSession
    /// Bump to animate the view so that the whole board fits on screen.
    var fitRequest: Int
    /// Bump to zoom one step in / out (for mouse and keyboard users; pinch also works).
    var zoomInRequest: Int = 0
    var zoomOutRequest: Int = 0

    static let margin = 4
    private static let baseCell: CGFloat = 40
    private static let zoomRange: ClosedRange<CGFloat> = 0.3...2.5

    @State private var zoom: CGFloat = 1
    @State private var zoomAtGestureStart: CGFloat?
    @State private var offset: CGSize = .zero
    @State private var offsetAtGestureStart: CGSize?
    @State private var viewSize: CGSize = .zero

    private var game: Game { session.game }
    private var cell: CGFloat { Self.baseCell * zoom }

    private var gridBounds: Board.Bounds {
        (game.board.bounds ?? Board.Bounds(minX: 0, maxX: 0, minY: 0, maxY: 0)).expanded(by: Self.margin)
    }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            .contentShape(Rectangle())
            .gesture(tapGesture)
            .simultaneousGesture(panGesture)
            .simultaneousGesture(zoomGesture)
            .onAppear { viewSize = proxy.size }
            .onChange(of: proxy.size) { _, size in viewSize = size }
        }
        .background(Palette.background)
        .clipped()
        .onChange(of: fitRequest) { fitBoard() }
        .onChange(of: zoomInRequest) { withAnimation(.easeOut(duration: 0.15)) { setZoom(zoom * 1.25) } }
        .onChange(of: zoomOutRequest) { withAnimation(.easeOut(duration: 0.15)) { setZoom(zoom / 1.25) } }
        .onChange(of: game.moves.count) { revealLastMoveIfNeeded() }
        .accessibilityElement()
        .accessibilityLabel("Game board, \(game.moves.count) marks placed")
    }

    // MARK: Geometry

    private func center(of c: Coord, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + offset.width + CGFloat(c.x) * cell,
                y: size.height / 2 + offset.height + CGFloat(c.y) * cell)
    }

    private func coord(at p: CGPoint, in size: CGSize) -> Coord {
        Coord(Int(((p.x - size.width / 2 - offset.width) / cell).rounded()),
              Int(((p.y - size.height / 2 - offset.height) / cell).rounded()))
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let b = gridBounds
        let topLeft = center(of: Coord(b.minX, b.minY), in: size)
        let boardRect = CGRect(x: topLeft.x - cell / 2, y: topLeft.y - cell / 2,
                               width: CGFloat(b.width) * cell, height: CGFloat(b.height) * cell)

        context.fill(Path(roundedRect: boardRect.insetBy(dx: -6, dy: -6), cornerRadius: 10), with: .color(Palette.paper))

        // Grid
        var grid = Path()
        for i in 0...b.width {
            let x = boardRect.minX + CGFloat(i) * cell
            grid.move(to: CGPoint(x: x, y: boardRect.minY))
            grid.addLine(to: CGPoint(x: x, y: boardRect.maxY))
        }
        for j in 0...b.height {
            let y = boardRect.minY + CGFloat(j) * cell
            grid.move(to: CGPoint(x: boardRect.minX, y: y))
            grid.addLine(to: CGPoint(x: boardRect.maxX, y: y))
        }
        context.stroke(grid, with: .color(Palette.grid), lineWidth: max(0.5, zoom * 0.8))

        // Last move highlight
        if let last = game.lastMove {
            let c = center(of: last, in: size)
            context.fill(Path(CGRect(x: c.x - cell / 2, y: c.y - cell / 2, width: cell, height: cell)),
                         with: .color(Palette.lastMove))
        }

        // Marks (only those on screen)
        let visible = CGRect(origin: .zero, size: size).insetBy(dx: -cell, dy: -cell)
        let lineWidth = max(1.5, cell * 0.1)
        for (c, player) in game.board.cells {
            let p = center(of: c, in: size)
            guard visible.contains(p) else { continue }
            let r = cell * 0.3
            switch player {
            case .x:
                var path = Path()
                path.move(to: CGPoint(x: p.x - r, y: p.y - r))
                path.addLine(to: CGPoint(x: p.x + r, y: p.y + r))
                path.move(to: CGPoint(x: p.x + r, y: p.y - r))
                path.addLine(to: CGPoint(x: p.x - r, y: p.y + r))
                context.stroke(path, with: .color(Palette.x), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            case .o:
                context.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                               with: .color(Palette.o), lineWidth: lineWidth)
            }
        }

        // Winning line
        if case .win(let winner, let line)? = game.outcome, let first = line.first, let last = line.last {
            var path = Path()
            path.move(to: center(of: first, in: size))
            path.addLine(to: center(of: last, in: size))
            let color = winner == .x ? Palette.x : Palette.o
            context.stroke(path, with: .color(color.opacity(0.45)),
                           style: StrokeStyle(lineWidth: cell * 0.35, lineCap: .round))
        }
    }

    // MARK: Gestures

    private var tapGesture: some Gesture {
        SpatialTapGesture().onEnded { value in
            let c = coord(at: value.location, in: viewSize)
            // Only cells on the drawn grid are playable; the grid grows as marks are added.
            guard gridBounds.contains(c) else { return }
            session.place(at: c)
        }
    }

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                let start = offsetAtGestureStart ?? offset
                offsetAtGestureStart = start
                offset = CGSize(width: start.width + value.translation.width,
                                height: start.height + value.translation.height)
            }
            .onEnded { _ in offsetAtGestureStart = nil }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = zoomAtGestureStart ?? zoom
                zoomAtGestureStart = start
                setZoom(start * value.magnification)
            }
            .onEnded { _ in zoomAtGestureStart = nil }
    }

    /// Zooms around the view's centre, keeping the cell under it in place.
    private func setZoom(_ newZoom: CGFloat) {
        let clamped = min(max(newZoom, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let ratio = clamped / zoom
        offset = CGSize(width: offset.width * ratio, height: offset.height * ratio)
        zoom = clamped
    }

    // MARK: Camera

    /// Frames the marks plus a 2-cell ring (not the whole playable margin), so marks stay large on
    /// narrow screens; the rest of the grid is a pan away.
    private func fitBoard() {
        guard viewSize.width > 0, viewSize.height > 0 else { return }
        let b = (game.board.bounds ?? Board.Bounds(minX: 0, maxX: 0, minY: 0, maxY: 0)).expanded(by: 2)
        let fitCell = min(viewSize.width / CGFloat(b.width + 1), viewSize.height / CGFloat(b.height + 1))
        let newZoom = min(max(fitCell / Self.baseCell, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let midX = CGFloat(b.minX + b.maxX) / 2
        let midY = CGFloat(b.minY + b.maxY) / 2
        withAnimation(.easeInOut(duration: 0.3)) {
            zoom = newZoom
            offset = CGSize(width: -midX * Self.baseCell * newZoom, height: -midY * Self.baseCell * newZoom)
        }
    }

    /// Pans to the newest mark if it landed off screen (e.g. the remote opponent played far away).
    private func revealLastMoveIfNeeded() {
        guard let last = game.lastMove, viewSize != .zero else { return }
        let p = center(of: last, in: viewSize)
        let safe = CGRect(origin: .zero, size: viewSize).insetBy(dx: cell, dy: cell)
        guard !safe.contains(p) else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            offset = CGSize(width: -CGFloat(last.x) * cell, height: -CGFloat(last.y) * cell)
        }
    }
}

enum Palette {
    // Mark colours. Dark variants are brighter so marks keep at least 4.5:1 contrast against the
    // dark board (X 5.6:1, O 5.3:1); light ones are X 4.8:1, O 3.9:1 on the paper board.
    static let x = Color(light: Color(red: 0.15, green: 0.40, blue: 0.85), dark: Color(red: 0.40, green: 0.65, blue: 1.0))
    static let o = Color(light: Color(red: 0.86, green: 0.27, blue: 0.22), dark: Color(red: 1.0, green: 0.45, blue: 0.40))
    static let background = Color(light: Color(red: 0.93, green: 0.91, blue: 0.86), dark: Color(red: 0.09, green: 0.09, blue: 0.10))
    static let paper = Color(light: Color(red: 0.98, green: 0.96, blue: 0.90), dark: Color(red: 0.17, green: 0.17, blue: 0.19))
    static let grid = Color(light: Color.black.opacity(0.18), dark: Color.white.opacity(0.16))
    static let lastMove = Color.yellow.opacity(0.28)

    static func color(for player: Player) -> Color { player == .x ? x : o }
}

extension Color {
    /// A colour that adapts to light/dark appearance.
    init(light: Color, dark: Color) {
        #if os(iOS)
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(dark) : NSColor(light)
        })
        #endif
    }
}
