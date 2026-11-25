import Foundation

/// Messages exchanged between two devices during a networked game.
public enum WireMessage: Codable, Equatable, Sendable {
    public static let protocolVersion = 1

    /// First message from each side. The side with the higher nonce plays X in the first round.
    case hello(version: Int, nonce: UInt64, name: String)
    /// `seq` is the move's index in the game (0 for the first move).
    case move(seq: Int, coord: Coord)
    case resign
    case offerDraw
    case acceptDraw
    case declineDraw
    /// Ask for another round. When both sides have asked, a new game starts with sides swapped.
    case rematch

    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public static func decode(_ data: Data) throws -> WireMessage {
        try JSONDecoder().decode(WireMessage.self, from: data)
    }
}
