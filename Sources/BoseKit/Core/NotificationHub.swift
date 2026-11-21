import BMAP
import BoseTransport

/// Fans out unsolicited packets: to commands awaiting a specific one, and to
/// any number of stream subscribers.
public actor NotificationHub {
    private struct Waiter {
        let address: FunctionAddress
        let match: @Sendable (BMAPPacket) -> Bool
        let continuation: CheckedContinuation<Result<BMAPPacket, TransportError>, Never>
        let timer: Task<Void, Never>
    }

    private var waiters: [UInt64: Waiter] = [:]
    private var subscribers: [UInt64: AsyncStream<BMAPPacket>.Continuation] = [:]
    private var nextID: UInt64 = 0

    public init() {}

    public func publish(_ packet: BMAPPacket) {
        for (id, waiter) in waiters where waiter.address == packet.address && waiter.match(packet) {
            waiters[id] = nil
            waiter.timer.cancel()
            waiter.continuation.resume(returning: .success(packet))
        }
        for subscriber in subscribers.values { subscriber.yield(packet) }
    }

    /// Waits for the next matching packet published after this call.
    public func next(at address: FunctionAddress, deadline: Duration,
                     where match: @escaping @Sendable (BMAPPacket) -> Bool)
        async throws(TransportError) -> BMAPPacket {
        nextID &+= 1
        let id = nextID
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let timer = Task { [weak self] in
                    // The timeout arm of a deadline race, not a state wait.
                    try? await Task.sleep(for: deadline)
                    guard !Task.isCancelled else { return }
                    await self?.expire(id)
                }
                waiters[id] = Waiter(address: address, match: match, continuation: continuation, timer: timer)
            }
        } onCancel: {
            Task { await self.expire(id) }
        }
        return try result.get()
    }

    public func stream() -> AsyncStream<BMAPPacket> {
        nextID &+= 1
        let id = nextID
        let (stream, continuation) = AsyncStream<BMAPPacket>.makeStream()
        subscribers[id] = continuation
        continuation.onTermination = { _ in Task { await self.unsubscribe(id) } }
        return stream
    }

    /// Fails all waiters and ends all streams (the link closed).
    public func finish(reason: String) {
        for waiter in waiters.values {
            waiter.timer.cancel()
            waiter.continuation.resume(returning: .failure(.linkClosed(reason)))
        }
        waiters.removeAll()
        for subscriber in subscribers.values { subscriber.finish() }
        subscribers.removeAll()
    }

    private func expire(_ id: UInt64) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        waiter.timer.cancel()
        waiter.continuation.resume(returning: .failure(.timeout(waiter.address)))
    }

    private func unsubscribe(_ id: UInt64) { subscribers[id] = nil }
}
