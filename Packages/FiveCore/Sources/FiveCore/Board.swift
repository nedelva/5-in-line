/// Sparse, unbounded board: only occupied cells are stored.
public struct Board: Sendable, Equatable {
    public private(set) var cells: [Coord: Player] = [:]

    /// Inclusive bounding box of all occupied cells.
    public struct Bounds: Equatable, Sendable {
        public var minX: Int, maxX: Int, minY: Int, maxY: Int

        public init(minX: Int, maxX: Int, minY: Int, maxY: Int) {
            self.minX = minX; self.maxX = maxX; self.minY = minY; self.maxY = maxY
        }

        public func expanded(by margin: Int) -> Bounds {
            Bounds(minX: minX - margin, maxX: maxX + margin, minY: minY - margin, maxY: maxY + margin)
        }

        public func contains(_ c: Coord) -> Bool {
            (minX...maxX).contains(c.x) && (minY...maxY).contains(c.y)
        }

        public var width: Int { maxX - minX + 1 }
        public var height: Int { maxY - minY + 1 }
    }

    public private(set) var bounds: Bounds?

    public init() {}

    public subscript(_ c: Coord) -> Player? { cells[c] }

    public var isEmpty: Bool { cells.isEmpty }
    public var count: Int { cells.count }

    mutating func set(_ player: Player, at c: Coord) {
        cells[c] = player
        if var b = bounds {
            b.minX = min(b.minX, c.x); b.maxX = max(b.maxX, c.x)
            b.minY = min(b.minY, c.y); b.maxY = max(b.maxY, c.y)
            bounds = b
        } else {
            bounds = Bounds(minX: c.x, maxX: c.x, minY: c.y, maxY: c.y)
        }
    }

    mutating func remove(at c: Coord) {
        cells[c] = nil
        bounds = Self.computeBounds(cells.keys)
    }

    private static func computeBounds(_ coords: some Collection<Coord>) -> Bounds? {
        guard let first = coords.first else { return nil }
        var b = Bounds(minX: first.x, maxX: first.x, minY: first.y, maxY: first.y)
        for c in coords {
            b.minX = min(b.minX, c.x); b.maxX = max(b.maxX, c.x)
            b.minY = min(b.minY, c.y); b.maxY = max(b.maxY, c.y)
        }
        return b
    }

    /// The maximal contiguous run of `c`'s colour through `c` in direction `d`, ordered along `d`.
    public func run(through c: Coord, direction d: Direction) -> [Coord] {
        guard let player = cells[c] else { return [] }
        var back: [Coord] = []
        var p = c.offset(by: d.reversed)
        while cells[p] == player { back.append(p); p = p.offset(by: d.reversed) }
        var line = Array(back.reversed())
        line.append(c)
        p = c.offset(by: d)
        while cells[p] == player { line.append(p); p = p.offset(by: d) }
        return line
    }
}
