/// What a byte channel reports to its single consumer.
public enum ChannelEvent: Sendable, Equatable {
    case bytes([UInt8])
    /// The peer or the system closed the channel. Delivered at most once,
    /// after which the event stream finishes.
    case closed(reason: String)
}

/// A bidirectional, ordered byte pipe to one device: RFCOMM in production,
/// scripted fakes in tests and previews.
///
/// `events` is single-consumer; the `RequestCorrelator` owns it.
public protocol ByteChannel: Sendable {
    var events: AsyncStream<ChannelEvent> { get }
    func write(_ bytes: [UInt8]) async throws(TransportError)
    /// Idempotent. Finishes `events`.
    func close() async
}
