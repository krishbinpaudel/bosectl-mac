import BMAP
@testable import BoseTransport

/// In-memory `ByteChannel`. Records every write and lets tests script replies,
/// inject unsolicited packets, and simulate the peer closing the link.
actor FakeByteChannel: ByteChannel {
    typealias Responder = @Sendable (BMAPPacket) -> [BMAPPacket]

    nonisolated let events: AsyncStream<ChannelEvent>
    private let continuation: AsyncStream<ChannelEvent>.Continuation
    private var responder: Responder?
    private var framer = BMAPFramer()
    private(set) var writes: [BMAPPacket] = []
    private(set) var inFlightHighWater = 0
    var writeError: TransportError?

    init(responder: Responder? = nil) {
        (events, continuation) = AsyncStream.makeStream()
        self.responder = responder
    }

    func setResponder(_ responder: Responder?) { self.responder = responder }
    func failWrites(with error: TransportError?) { writeError = error }

    func write(_ bytes: [UInt8]) async throws(TransportError) {
        if let writeError { throw writeError }
        let packets = framer.push(bytes)
        writes.append(contentsOf: packets)
        for packet in packets {
            for reply in responder?(packet) ?? [] { inject(reply) }
        }
    }

    func close() async { continuation.finish() }

    func inject(_ packet: BMAPPacket) {
        continuation.yield(.bytes(try! packet.encoded()))
    }

    func inject(_ packets: [BMAPPacket]) { packets.forEach(inject) }

    func inject(raw: [UInt8]) { continuation.yield(.bytes(raw)) }

    func closeRemotely(_ reason: String) {
        continuation.yield(.closed(reason: reason))
        continuation.finish()
    }
}

extension BMAPPacket {
    static func status(_ fblock: UInt8, _ function: UInt8, _ payload: [UInt8] = []) -> BMAPPacket {
        BMAPPacket(address: .init(fblock, function), op: .status, payload: payload)
    }
}
