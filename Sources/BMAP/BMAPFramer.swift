/// Streaming BMAP decoder. Feed it bytes in whatever chunks the transport
/// delivers; it yields complete packets and keeps any partial tail.
///
/// Recovery policy: the length field is one byte, so any four bytes frame
/// deterministically. The only invalid header is one whose operator nibble is
/// 8…15. On such a header the framer drops one byte and tries again. If the
/// buffer ever exceeds `maxBuffered` (a peer streaming garbage), it is cleared.
/// Dropped bytes are counted so the caller can log them.
public struct BMAPFramer: Sendable {
    public static let maxBuffered = 64 * 1024

    private var buffer: [UInt8] = []
    private var dropped = 0

    public init() {}

    public var bufferedByteCount: Int { buffer.count }

    /// Returns the number of bytes discarded since the last call, and resets it.
    public mutating func takeDroppedByteCount() -> Int {
        defer { dropped = 0 }
        return dropped
    }

    public mutating func push(_ chunk: [UInt8]) -> [BMAPPacket] {
        buffer.append(contentsOf: chunk)
        var packets: [BMAPPacket] = []
        var start = 0

        while buffer.count - start >= BMAPPacket.headerLength {
            let flags = buffer[start + 2]
            guard let op = BMAPOperator(rawValue: flags & 0x0F) else {
                start += 1
                dropped += 1
                continue
            }
            let length = Int(buffer[start + 3])
            let end = start + BMAPPacket.headerLength + length
            guard end <= buffer.count else { break }
            packets.append(BMAPPacket(
                address: FunctionAddress(buffer[start], buffer[start + 1]),
                deviceID: (flags >> 6) & 0x03,
                port: (flags >> 4) & 0x03,
                op: op,
                payload: Array(buffer[(start + BMAPPacket.headerLength)..<end])
            ))
            start = end
        }

        buffer.removeFirst(start)
        if buffer.count > Self.maxBuffered {
            dropped += buffer.count
            buffer.removeAll(keepingCapacity: false)
        }
        return packets
    }
}
