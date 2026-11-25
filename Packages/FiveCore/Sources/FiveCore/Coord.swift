/// A cell on the unbounded board. Coordinates may be negative.
public struct Coord: Hashable, Codable, Sendable, CustomStringConvertible {
    public var x: Int
    public var y: Int

    public init(_ x: Int, _ y: Int) {
        self.x = x
        self.y = y
    }

    public static let origin = Coord(0, 0)

    public func offset(by d: Direction, _ steps: Int = 1) -> Coord {
        Coord(x + d.dx * steps, y + d.dy * steps)
    }

    public var description: String { "(\(x), \(y))" }
}

/// One of the four line directions: across, down and the two diagonals.
public struct Direction: Hashable, Sendable {
    public let dx: Int
    public let dy: Int

    public static let horizontal = Direction(dx: 1, dy: 0)
    public static let vertical = Direction(dx: 0, dy: 1)
    public static let diagonal = Direction(dx: 1, dy: 1)
    public static let antiDiagonal = Direction(dx: 1, dy: -1)

    public static let all: [Direction] = [.horizontal, .vertical, .diagonal, .antiDiagonal]

    public var reversed: Direction { Direction(dx: -dx, dy: -dy) }
}
