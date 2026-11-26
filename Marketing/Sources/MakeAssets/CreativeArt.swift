import SwiftUI
import FiveCore

/// App Store creative assets. Sizes and art safe areas follow App Store Connect's
/// "Creative assets specifications": key art stays inside the safe area, and the background
/// extends over the whole canvas.
enum CreativeArt {
    struct Spec {
        let name: String
        let size: CGSize
        let safe: CGRect
    }

    static let header = Spec(name: "header-3840x1646", size: CGSize(width: 3840, height: 1646),
                             safe: CGRect(x: 1097, y: 493, width: 1646, height: 661))
    static let search = Spec(name: "search-results-3840x2560", size: CGSize(width: 3840, height: 2560),
                             safe: CGRect(x: 836, y: 765, width: 2168, height: 1030))
    static let universal = Spec(name: "universal-5244x2950", size: CGSize(width: 5244, height: 2950),
                                safe: CGRect(x: 1921, y: 660, width: 1402, height: 962))

    @MainActor
    static func renderAll(to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Output.png(HeaderArt(spec: header), size: header.size, to: dir.appending(path: "\(header.name).png"))
        try Output.png(SearchArt(spec: search), size: search.size, to: dir.appending(path: "\(search.name).png"))
        try Output.png(UniversalArt(spec: universal), size: universal.size, to: dir.appending(path: "\(universal.name).png"))
        // Same art with the safe area outlined, for checking only (don't upload).
        for spec in [header, search, universal] {
            let view: AnyView = switch spec.name {
            case header.name: AnyView(HeaderArt(spec: spec))
            case search.name: AnyView(SearchArt(spec: spec))
            default: AnyView(UniversalArt(spec: spec))
            }
            try Output.png(view.overlay(alignment: .topLeading) { SafeAreaGuide(rect: spec.safe) },
                           size: spec.size, to: dir.appending(path: "check-safe-area-\(spec.name).png"))
        }
    }
}

/// Night background: endless grid with scattered marks that fade towards the safe area,
/// so the key art in the middle stays clean.
struct NightBackdrop: View {
    var size: CGSize
    var safe: CGRect
    var cell: CGFloat

    var body: some View {
        ZStack {
            Brand.nightGradient
            Canvas { context, s in
                let cols = Int(s.width / cell) + 2, rows = Int(s.height / cell) + 2
                var grid = Path()
                for i in 0...cols { let x = CGFloat(i) * cell; grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: s.height)) }
                for j in 0...rows { let y = CGFloat(j) * cell; grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: s.width, y: y)) }
                context.stroke(grid, with: .color(Brand.nightGrid), lineWidth: max(2, cell * 0.02))

                // Deterministic scatter: short diagonal and straight runs, like a game in progress.
                var rng = SplitMix(seed: 5)
                let center = CGPoint(x: safe.midX, y: safe.midY)
                let keepOut = safe.insetBy(dx: -cell * 1.2, dy: -cell * 1.2)
                let reach = hypot(s.width, s.height) / 2
                var used = Set<Int>()
                for _ in 0..<(cols * rows / 5) {
                    let i = Int(rng.next() % UInt64(cols)), j = Int(rng.next() % UInt64(rows))
                    guard used.insert(j * cols + i).inserted else { continue }
                    let p = CGPoint(x: (CGFloat(i) + 0.5) * cell, y: (CGFloat(j) + 0.5) * cell)
                    guard !keepOut.contains(p) else { continue }
                    let d = hypot(p.x - center.x, p.y - center.y) / reach
                    var ctx = context
                    ctx.opacity = min(0.55, 0.15 + d * 0.6)
                    let player: Player = rng.next() % 2 == 0 ? .x : .o
                    MarkPainter.draw(player, at: p, radius: cell * 0.28, lineWidth: cell * 0.09,
                                     color: player == .x ? Brand.xNight : Brand.oNight, in: &ctx)
                }
            }
            RadialGradient(colors: [Brand.nightTop.opacity(0.9), .clear], center: UnitPoint(
                x: safe.midX / size.width, y: safe.midY / size.height),
                           startRadius: 0, endRadius: max(safe.width, safe.height) * 0.85)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The app's real end-of-game position, drawn like the in-app board on a paper card.
struct BoardCard: View {
    var side: CGFloat

    var body: some View {
        BoardArt(game: Scripted.game(), cell: side / 8.6, focus: CGPoint(x: 0, y: 0), style: .paper)
            .frame(width: side, height: side)
            .background(Brand.paper)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.06, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: side * 0.05, y: side * 0.02)
    }
}

struct Wordmark: View {
    var size: CGFloat
    var body: some View {
        Text("Five in Line")
            .font(Brand.title(size))
            .foregroundStyle(Brand.caption)
            .tracking(-size * 0.01)
    }
}

/// Product page header (21:9): brand mark + name, centred in the safe area.
struct HeaderArt: View {
    let spec: CreativeArt.Spec

    var body: some View {
        ZStack(alignment: .topLeading) {
            NightBackdrop(size: spec.size, safe: spec.safe, cell: 150)
            VStack(spacing: 36) {
                MarkRow(marks: [.x, .x, .x, .x, .x], size: 150, spacing: 46)
                Wordmark(size: 220)
            }
            .frame(width: spec.safe.width, height: spec.safe.height)
            .offset(x: spec.safe.minX, y: spec.safe.minY)
        }
        .frame(width: spec.size.width, height: spec.size.height)
    }
}

/// Search results (3:2): real gameplay plus a short phrase, to make the game obvious at a glance.
struct SearchArt: View {
    let spec: CreativeArt.Spec

    var body: some View {
        ZStack(alignment: .topLeading) {
            NightBackdrop(size: spec.size, safe: spec.safe, cell: 170)
            HStack(spacing: 90) {
                BoardCard(side: spec.safe.height)
                VStack(alignment: .leading, spacing: 40) {
                    Text("Line up\nexactly five.")
                        .font(Brand.title(168))
                        .foregroundStyle(Brand.caption)
                        .lineSpacing(-10)
                    Text("Two players. A board that\ngrows as you play.")
                        .font(Brand.body(76))
                        .foregroundStyle(Brand.subcaption)
                }
                .fixedSize()
            }
            .frame(width: spec.safe.width, height: spec.safe.height)
            .offset(x: spec.safe.minX, y: spec.safe.minY)
        }
        .frame(width: spec.size.width, height: spec.size.height)
    }
}

/// Universal asset (16:9) used for both header and search results.
struct UniversalArt: View {
    let spec: CreativeArt.Spec

    var body: some View {
        ZStack(alignment: .topLeading) {
            NightBackdrop(size: spec.size, safe: spec.safe, cell: 200)
            HStack(spacing: 64) {
                BoardCard(side: 690)
                VStack(alignment: .leading, spacing: 34) {
                    MarkRow(marks: [.x, .x, .x, .x, .x], size: 96, spacing: 26)
                        .padding(.leading, -24)
                    Text("Five\nin Line")
                        .font(Brand.title(184))
                        .foregroundStyle(Brand.caption)
                        .lineSpacing(-14)
                }
                .fixedSize()
            }
            .frame(width: spec.safe.width, height: spec.safe.height)
            .offset(x: spec.safe.minX, y: spec.safe.minY)
        }
        .frame(width: spec.size.width, height: spec.size.height)
    }
}

struct SafeAreaGuide: View {
    let rect: CGRect
    var body: some View {
        Rectangle()
            .strokeBorder(Color.green, style: StrokeStyle(lineWidth: 6, dash: [30, 20]))
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
    }
}

/// Small deterministic RNG so the artwork is identical on every run.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
