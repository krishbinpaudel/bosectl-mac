import BMAP
import os

/// Turns a byte channel into request/response exchanges plus a stream of
/// unsolicited packets.
///
/// Invariants:
/// - At most one request is in flight; others wait in FIFO order.
/// - A request completes on the first terminal packet (`status`, `result`,
///   `error`) at its own address. Any other packet that is neither collected
///   for the in-flight request nor a `processing` keep-alive for it is
///   published on `notifications`.
/// - Every request ends exactly once: reply, device error, deadline, write
///   failure, cancellation, or link closure.
/// - After the link closes, every pending and future request fails with
///   `.linkClosed`, and both streams finish.
public actor RequestCorrelator {
    /// Unsolicited packets, in arrival order.
    public nonisolated let notifications: AsyncStream<BMAPPacket>
    /// Yields the close reason once, then finishes.
    public nonisolated let closed: AsyncStream<String>

    /// `processing` packets may extend a request to this multiple of its deadline.
    static let processingExtensionCap = 3

    private typealias Completion = CheckedContinuation<Result<BMAPResponse, TransportError>, Never>

    private struct Pending {
        let id: UInt64
        let request: BMAPRequest
        let completion: Completion
    }

    private struct InFlight {
        let pending: Pending
        let startedAt: ContinuousClock.Instant
        var collected: [BMAPPacket] = []
        var deadlineTask: Task<Void, Never>?
    }

    private let channel: any ByteChannel
    private let logger: Logger
    private let notificationSink: AsyncStream<BMAPPacket>.Continuation
    private let closedSink: AsyncStream<String>.Continuation
    private var framer = BMAPFramer()
    private var queue: [Pending] = []
    private var inFlight: InFlight?
    private var nextID: UInt64 = 0
    private var readerTask: Task<Void, Never>?
    private var closeReason: String?

    public init(channel: any ByteChannel, logger: Logger = Logger(.disabled)) {
        self.channel = channel
        self.logger = logger
        (notifications, notificationSink) = AsyncStream.makeStream()
        (closed, closedSink) = AsyncStream.makeStream()
    }

    /// Begins consuming the channel. Idempotent.
    public func start() {
        guard readerTask == nil, closeReason == nil else { return }
        let events = channel.events
        readerTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                await self.handle(event)
            }
            await self?.linkDidClose("channel ended")
        }
    }

    public func send(_ request: BMAPRequest) async throws(TransportError) -> BMAPResponse {
        if let closeReason { throw .linkClosed(closeReason) }
        nextID &+= 1
        let id = nextID
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { (completion: Completion) in
                queue.append(Pending(id: id, request: request, completion: completion))
                startNextIfIdle()
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
        return try result.get()
    }

    /// Closes the channel and fails everything outstanding.
    public func shutdown() async {
        readerTask?.cancel()
        await channel.close()
        linkDidClose("shutdown")
    }

    // MARK: - Request lifecycle

    private func startNextIfIdle() {
        guard inFlight == nil, closeReason == nil, !queue.isEmpty else { return }
        let next = queue.removeFirst()
        inFlight = InFlight(pending: next, startedAt: .now)
        let bytes: [UInt8]
        do {
            bytes = try next.request.packet.encoded()
        } catch {
            finish(next.id, .failure(.writeFailed(-1)))
            return
        }
        logger.debug("→ \(next.request.packet.address, privacy: .public) \(next.request.packet.op.rawValue) \(hex(next.request.packet.payload), privacy: .public)")
        Task { await self.write(bytes, for: next.id) }
    }

    private func write(_ bytes: [UInt8], for id: UInt64) async {
        do {
            try await channel.write(bytes)
        } catch {
            finish(id, .failure(error))
            return
        }
        guard let current = inFlight, current.pending.id == id else { return }
        if current.pending.request.completion == .noReply {
            finish(id, .success(BMAPResponse(reply: nil)))
        } else {
            armDeadline(for: id, after: current.pending.request.deadline)
        }
    }

    private func armDeadline(for id: UInt64, after delay: Duration) {
        inFlight?.deadlineTask?.cancel()
        inFlight?.deadlineTask = Task { [weak self] in
            // The timeout arm of a deadline race, not a state wait.
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.deadlineFired(for: id)
        }
    }

    private func deadlineFired(for id: UInt64) {
        guard let current = inFlight, current.pending.id == id else { return }
        let address = current.pending.request.packet.address
        if case .collect = current.pending.request.completion, !current.collected.isEmpty {
            finish(id, .success(BMAPResponse(reply: nil, collected: current.collected)))
        } else {
            logger.notice("timeout waiting for \(address, privacy: .public)")
            finish(id, .failure(.timeout(address)))
        }
    }

    private func cancel(_ id: UInt64) {
        if let index = queue.firstIndex(where: { $0.id == id }) {
            let pending = queue.remove(at: index)
            pending.completion.resume(returning: .failure(.timeout(pending.request.packet.address)))
        } else if let current = inFlight, current.pending.id == id {
            finish(id, .failure(.timeout(current.pending.request.packet.address)))
        }
    }

    /// Ends the in-flight request `id` (if it still is in flight) and starts the next.
    private func finish(_ id: UInt64, _ result: Result<BMAPResponse, TransportError>) {
        guard let current = inFlight, current.pending.id == id else { return }
        current.deadlineTask?.cancel()
        inFlight = nil
        current.pending.completion.resume(returning: result)
        startNextIfIdle()
    }

    // MARK: - Inbound

    private func handle(_ event: ChannelEvent) {
        switch event {
        case .bytes(let chunk):
            for packet in framer.push(chunk) { route(packet) }
            let dropped = framer.takeDroppedByteCount()
            if dropped > 0 { logger.error("framer dropped \(dropped) byte(s)") }
        case .closed(let reason):
            linkDidClose(reason)
        }
    }

    private func route(_ packet: BMAPPacket) {
        logger.debug("← \(packet.address, privacy: .public) \(packet.op.rawValue) \(hex(packet.payload), privacy: .public)")
        guard let current = inFlight else {
            notificationSink.yield(packet)
            return
        }
        let request = current.pending.request
        let id = current.pending.id

        if packet.address == request.packet.address {
            switch packet.op {
            case .error:
                let code = DeviceErrorCode(rawValue: packet.payload.first ?? 0)
                finish(id, .failure(.device(code, packet.address)))
                return
            case .status, .result:
                finish(id, .success(BMAPResponse(reply: packet, collected: current.collected)))
                return
            case .processing:
                if request.completion == .accepted {
                    finish(id, .success(BMAPResponse(reply: packet, collected: current.collected)))
                } else {
                    extendDeadline(of: current)
                }
                return
            case .set, .get, .setGet, .start:
                break
            }
        }

        if case .collect(let addresses) = request.completion, addresses.contains(packet.address) {
            inFlight?.collected.append(packet)
            return
        }
        notificationSink.yield(packet)
    }

    private func extendDeadline(of current: InFlight) {
        let deadline = current.pending.request.deadline
        let cap = current.startedAt + deadline * Self.processingExtensionCap
        let now = ContinuousClock.now
        let target = min(now + deadline, cap)
        armDeadline(for: current.pending.id, after: target - now)
    }

    private func linkDidClose(_ reason: String) {
        guard closeReason == nil else { return }
        closeReason = reason
        logger.notice("link closed: \(reason, privacy: .public)")
        if let current = inFlight {
            current.deadlineTask?.cancel()
            inFlight = nil
            current.pending.completion.resume(returning: .failure(.linkClosed(reason)))
        }
        let waiting = queue
        queue.removeAll()
        for pending in waiting {
            pending.completion.resume(returning: .failure(.linkClosed(reason)))
        }
        closedSink.yield(reason)
        closedSink.finish()
        notificationSink.finish()
    }
}

private func hex(_ bytes: [UInt8]) -> String {
    bytes.map { byte in
        let digits = String(byte, radix: 16)
        return byte < 0x10 ? "0" + digits : digits
    }.joined(separator: " ")
}
