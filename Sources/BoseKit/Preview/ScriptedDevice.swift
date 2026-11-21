import BMAP
import BoseTransport

/// A `ByteChannel` that behaves like a BMAP device: each written packet is
/// answered by the handler registered for its address. Unknown addresses get
/// `error [unsupportedFunction]`, as real devices do.
///
/// Used by unit tests, SwiftUI previews and `--snapshot`.
public actor ScriptedDevice: ByteChannel {
    public typealias Handler = @Sendable (BMAPPacket) -> [BMAPPacket]

    public nonisolated let events: AsyncStream<ChannelEvent>
    private let sink: AsyncStream<ChannelEvent>.Continuation
    private var handlers: [FunctionAddress: Handler]
    private var framer = BMAPFramer()
    public private(set) var writes: [BMAPPacket] = []
    private var isClosed = false

    public init(handlers: [FunctionAddress: Handler] = [:]) {
        (events, sink) = AsyncStream.makeStream()
        self.handlers = handlers
    }

    public func reply(to address: FunctionAddress, with handler: @escaping Handler) {
        handlers[address] = handler
    }

    public func removeHandler(for address: FunctionAddress) { handlers[address] = nil }

    public func write(_ bytes: [UInt8]) async throws(TransportError) {
        guard !isClosed else { throw .notOpen }
        for packet in framer.push(bytes) {
            writes.append(packet)
            let replies = handlers[packet.address]?(packet)
                ?? [BMAPPacket(address: packet.address, op: .error, payload: [4])]
            for reply in replies { emit(reply) }
        }
    }

    public func close() async {
        guard !isClosed else { return }
        isClosed = true
        sink.finish()
    }

    /// Sends an unsolicited packet to the host.
    public func emit(_ packet: BMAPPacket) {
        guard !isClosed, let bytes = try? packet.encoded() else { return }
        sink.yield(.bytes(bytes))
    }

    /// Simulates the device going away.
    public func closeRemotely(_ reason: String = "Bluetooth connection lost") {
        guard !isClosed else { return }
        isClosed = true
        sink.yield(.closed(reason: reason))
        sink.finish()
    }
}

public extension BMAPPacket {
    static func status(_ address: FunctionAddress, _ payload: [UInt8] = []) -> BMAPPacket {
        BMAPPacket(address: address, op: .status, payload: payload)
    }
}
