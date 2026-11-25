import Foundation

/// A connected link to exactly one opponent.
@MainActor
public protocol GameTransport: AnyObject {
    /// Delivers messages from the opponent. Messages that arrive before this is set are buffered.
    var onMessage: ((WireMessage) -> Void)? { get set }
    /// Called once if the link is lost. The argument is a user-facing reason.
    var onDisconnect: ((String) -> Void)? { get set }
    var opponentName: String { get }
    func send(_ message: WireMessage)
    func close()
}

/// Shared buffering/dispatch so concrete transports only deal with their framework.
@MainActor
open class BufferedTransport {
    public init() {}

    private var pending: [WireMessage] = []
    private var disconnectReason: String?
    public private(set) var isClosed = false

    public var onMessage: ((WireMessage) -> Void)? {
        didSet {
            guard let onMessage else { return }
            let queued = pending
            pending.removeAll()
            queued.forEach(onMessage)
        }
    }

    public var onDisconnect: ((String) -> Void)? {
        didSet {
            if let reason = disconnectReason, let onDisconnect {
                disconnectReason = nil
                onDisconnect(reason)
            }
        }
    }

    public func deliver(_ data: Data) {
        guard !isClosed else { return }
        guard let message = try? WireMessage.decode(data) else {
            reportDisconnect("Received an unreadable message from the opponent.")
            return
        }
        if let onMessage { onMessage(message) } else { pending.append(message) }
    }

    public func reportDisconnect(_ reason: String) {
        guard !isClosed else { return }
        isClosed = true
        if let onDisconnect { onDisconnect(reason) } else { disconnectReason = reason }
    }

    public func markClosed() { isClosed = true }

    public func encode(_ message: WireMessage) -> Data? {
        try? message.encoded()
    }
}
