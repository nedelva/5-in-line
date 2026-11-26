import SwiftUI
import FiveCore

/// App icon: five X's in a diagonal line on a night grid, with a winning stroke and two O's.
struct IconView: View {
    var size: CGFloat = 1024

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.16, green: 0.23, blue: 0.40), Brand.nightBottom],
                           center: .init(x: 0.5, y: 0.42), startRadius: 0, endRadius: size * 0.75)
            Canvas { context, s in
                // Keep the end marks clear of the rounded-corner mask iOS applies.
                let cell = s.width / 6.4
                let c = CGPoint(x: s.width / 2, y: s.height / 2)
                func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * cell, y: c.y + y * cell) }

                // Grid lines between cells.
                var grid = Path()
                for i in -3...3 {
                    let v = CGFloat(i) + 0.5
                    grid.move(to: p(v, -3)); grid.addLine(to: p(v, 3))
                    grid.move(to: p(-3, v)); grid.addLine(to: p(3, v))
                }
                context.stroke(grid, with: .color(.white.opacity(0.10)), lineWidth: s.width * 0.006)

                // Winning stroke.
                var stroke = Path()
                stroke.move(to: p(-2, 2)); stroke.addLine(to: p(2, -2))
                context.stroke(stroke, with: .color(Brand.xNight.opacity(0.32)),
                               style: StrokeStyle(lineWidth: cell * 0.62, lineCap: .round))

                let r = cell * 0.3, lw = cell * 0.13
                for i in -2...2 {
                    MarkPainter.draw(.x, at: p(CGFloat(i), CGFloat(-i)), radius: r, lineWidth: lw,
                                     color: Brand.xNight, in: &context)
                }
                for (x, y) in [(-1, -1), (1, 1)] as [(CGFloat, CGFloat)] {
                    MarkPainter.draw(.o, at: p(x, y), radius: r, lineWidth: lw, color: Brand.oNight, in: &context)
                }
            }
        }
        .frame(width: size, height: size)
    }
}
