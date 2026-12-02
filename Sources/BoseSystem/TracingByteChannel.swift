import BMAP
import BoseTransport
import Foundation

/// Wraps a channel and writes every packet, both ways, to a log file, so a
/// report from someone else's headphones shows exactly what was said.
/// Lines look like `QC35 II → 1.2 get` and `QC35 II ← 1.2 status 00 42 6f …`.
public final class TracingByteChannel: ByteChannel {
    public let events: AsyncStream<ChannelEvent>
    private let base: any ByteChannel
    private let label: String
    private let sink: FileLogSink

    public init(_ base: any ByteChannel, label: String, sink: FileLogSink) {
        self.base = base
        self.label = label
        self.sink = sink
        let (stream, continuation) = AsyncStream<ChannelEvent>.makeStream()
        events = stream
        let upstream = base.events
        Task {
            var framer = BMAPFramer()
            for await event in upstream {
                switch event {
                case .bytes(let bytes):
                    for packet in framer.push(bytes) { sink.write("\(label) ← \(Self.describe(packet))") }
                case .closed(let reason):
                    sink.write("\(label) closed: \(reason)")
                }
                continuation.yield(event)
            }
            continuation.finish()
        }
    }

    public func write(_ bytes: [UInt8]) async throws(TransportError) {
        var framer = BMAPFramer()
        for packet in framer.push(bytes) { sink.write("\(label) → \(Self.describe(packet))") }
        do {
            try await base.write(bytes)
        } catch {
            sink.write("\(label) write failed: \(error)")
            throw error
        }
    }

    public func close() async {
        sink.write("\(label) closed by bosectl")
        await base.close()
    }

    static func describe(_ packet: BMAPPacket) -> String {
        let payload = packet.payload.isEmpty ? "" : " " + hex(packet.payload)
        return "\(packet.address) \(packet.op)\(payload)"
    }
}

func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
}
