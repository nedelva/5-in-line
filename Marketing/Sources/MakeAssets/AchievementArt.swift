import SwiftUI
import FiveCore

/// 1024×1024 achievement images in the icon's style. Game Center shows them in a circle,
/// so all artwork stays inside the central circle.
enum AchievementArt {
    /// File name (matches the achievement ID suffix in Marketing/GameCenter.md) and its badge.
    @MainActor static var all: [(String, AnyView)] { [
        ("first_online_win", AnyView(SymbolBadge(symbol: "globe", mark: .x))),
        ("first_nearby_win", AnyView(SymbolBadge(symbol: "antenna.radiowaves.left.and.right", mark: .x))),
        ("diagonal_win", AnyView(LineBadge(count: 5, diagonal: true, mark: .x))),
        ("win_as_o", AnyView(SingleMarkBadge(mark: .o))),
        ("online_wins_10", AnyView(NumberBadge(number: "10"))),
        ("online_wins_50", AnyView(NumberBadge(number: "50"))),
        ("overline", AnyView(LineBadge(count: 6, diagonal: false, mark: .x, crossedOut: true))),
        ("quick_win", AnyView(SymbolBadge(symbol: "bolt.fill", mark: .x))),
    ] }

    @MainActor
    static func renderAll(to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, badge) in all {
            try Output.png(BadgeFrame { badge }, size: CGSize(width: 1024, height: 1024),
                           to: dir.appending(path: "\(name).png"))
        }
    }
}

/// Night background with a ring, like a medal.
private struct BadgeFrame<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Brand.nightBottom
            Circle()
                .fill(RadialGradient(colors: [Color(red: 0.18, green: 0.26, blue: 0.45), Brand.nightBottom],
                                     center: .init(x: 0.5, y: 0.4), startRadius: 0, endRadius: 520))
                .frame(width: 940, height: 940)
            Circle()
                .strokeBorder(LinearGradient(colors: [Brand.xNight.opacity(0.9), Brand.oNight.opacity(0.7)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 36)
                .frame(width: 900, height: 900)
            content
        }
        .frame(width: 1024, height: 1024)
    }
}

private struct MarkShape: View {
    let mark: Player
    let size: CGFloat

    var body: some View {
        Canvas { context, s in
            MarkPainter.draw(mark, at: CGPoint(x: s.width / 2, y: s.height / 2), radius: s.width * 0.42,
                             lineWidth: s.width * 0.15, color: mark == .x ? Brand.xNight : Brand.oNight, in: &context)
        }
        .frame(width: size, height: size)
    }
}

private struct SymbolBadge: View {
    let symbol: String
    let mark: Player

    var body: some View {
        ZStack {
            Image(systemName: symbol)
                .font(.system(size: 330, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .offset(y: -60)
            MarkShape(mark: mark, size: 190)
                .offset(x: 180, y: 190)
        }
    }
}

private struct SingleMarkBadge: View {
    let mark: Player
    var body: some View {
        ZStack {
            Circle().fill(Brand.oNight.opacity(0.18)).frame(width: 560)
            MarkShape(mark: mark, size: 420)
        }
    }
}

private struct NumberBadge: View {
    let number: String
    var body: some View {
        VStack(spacing: 6) {
            Text(number)
                .font(.system(size: 400, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            HStack(spacing: 22) {
                ForEach(0..<3) { _ in MarkShape(mark: .x, size: 70) }
            }
        }
        .offset(y: -10)
    }
}

private struct LineBadge: View {
    let count: Int
    let diagonal: Bool
    let mark: Player
    var crossedOut = false

    var body: some View {
        Canvas { context, s in
            let step: CGFloat = diagonal ? 108 : (count > 5 ? 96 : 112)
            let center = CGPoint(x: s.width / 2, y: s.height / 2)
            let dir = diagonal ? CGVector(dx: 1, dy: -1) : CGVector(dx: 1, dy: 0)
            let half = CGFloat(count - 1) / 2
            func p(_ i: Int) -> CGPoint {
                CGPoint(x: center.x + (CGFloat(i) - half) * step * dir.dx, y: center.y + (CGFloat(i) - half) * step * dir.dy)
            }
            var line = Path()
            line.move(to: p(0)); line.addLine(to: p(count - 1))
            context.stroke(line, with: .color(Brand.xNight.opacity(0.32)),
                           style: StrokeStyle(lineWidth: step * 0.62, lineCap: .round))
            for i in 0..<count {
                MarkPainter.draw(mark, at: p(i), radius: step * 0.32, lineWidth: step * 0.17,
                                 color: Brand.xNight, in: &context)
            }
            if crossedOut {
                var slash = Path()
                slash.move(to: CGPoint(x: center.x - 330, y: center.y + 200))
                slash.addLine(to: CGPoint(x: center.x + 330, y: center.y - 200))
                context.stroke(slash, with: .color(Brand.oNight), style: StrokeStyle(lineWidth: 34, lineCap: .round))
            }
        }
        .frame(width: 1024, height: 1024)
    }
}
