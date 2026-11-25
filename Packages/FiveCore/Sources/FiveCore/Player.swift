public enum Player: String, Codable, Sendable, CaseIterable, CustomStringConvertible {
    case x
    case o

    public var other: Player { self == .x ? .o : .x }

    public var symbol: String { self == .x ? "X" : "O" }

    public var description: String { symbol }
}
