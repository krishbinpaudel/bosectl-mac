import BMAP
import BoseTransport

/// The only way features talk to the device. Enforces the capability gate:
/// nothing is written to an address the device has not been found to support.
public struct FeatureContext: Sendable {
    /// Read-back retry schedule; the last interval repeats until the deadline.
    static let readBackBackoff: [Duration] = [.milliseconds(200), .milliseconds(400), .milliseconds(800)]

    public let capabilities: CapabilitySet
    public let hub: NotificationHub
    private let correlator: RequestCorrelator
    private let writes = KeyedSerializer()

    public init(correlator: RequestCorrelator, capabilities: CapabilitySet, hub: NotificationHub) {
        self.correlator = correlator
        self.capabilities = capabilities
        self.hub = hub
    }

    /// Read-modify-write of a multi-field setting: reads `address`, applies
    /// `change` to the payload and writes it back with setGet. Calls for the
    /// same address run one at a time, so features sharing one setting (e.g.
    /// 31.10: noise cancelling and Immersive Audio) can't undo each other.
    public func modify(_ address: FunctionAddress,
                       _ change: @escaping @Sendable ([UInt8]) throws(DecodeError) -> [UInt8])
        async throws(TransportError) -> BMAPPacket {
        try gate(address)
        return try await writes.run(address) { () async throws(TransportError) -> BMAPPacket in
            let current = try await self.get(address).payload
            let updated = try decoding { () throws(DecodeError) in try change(current) }
            return try await self.setGet(address, updated)
        }
    }

    public func get(_ address: FunctionAddress, _ payload: [UInt8] = [],
                    deadline: Duration = BMAPRequest.defaultDeadline) async throws(TransportError) -> BMAPPacket {
        try await reply(to: BMAPPacket(address: address, op: .get, payload: payload), deadline: deadline)
    }

    public func setGet(_ address: FunctionAddress, _ payload: [UInt8],
                       deadline: Duration = BMAPRequest.defaultDeadline) async throws(TransportError) -> BMAPPacket {
        try await reply(to: BMAPPacket(address: address, op: .setGet, payload: payload), deadline: deadline)
    }

    public func start(_ address: FunctionAddress, _ payload: [UInt8],
                      completion: CompletionRule = .terminalReply,
                      deadline: Duration = BMAPRequest.defaultDeadline) async throws(TransportError) -> BMAPResponse {
        try gate(address)
        let request = BMAPRequest(packet: BMAPPacket(address: address, op: .start, payload: payload),
                                  completion: completion, deadline: deadline)
        return try await correlator.send(request)
    }

    /// Re-reads `address` with backoff until `until(decoded)` holds. This is a
    /// bounded wait on a condition, used where the device confirms a command
    /// only through later state.
    public func readBack<T: Sendable>(_ address: FunctionAddress, _ payload: [UInt8] = [],
                                      deadline: Duration,
                                      decode: @Sendable (BMAPPacket) throws(DecodeError) -> T,
                                      until satisfied: @Sendable (T) -> Bool) async throws(TransportError) -> T {
        try gate(address)
        let clock = ContinuousClock()
        let end = clock.now + deadline
        var attempt = 0
        while true {
            let packet = try await get(address, payload)
            let value = try decoding { () throws(DecodeError) in try decode(packet) }
            if satisfied(value) { return value }
            let pause = Self.readBackBackoff[min(attempt, Self.readBackBackoff.count - 1)]
            attempt += 1
            guard clock.now + pause < end else { throw .timeout(address) }
            do { try await clock.sleep(for: pause) } catch { throw .timeout(address) }
        }
    }

    /// Waits for an unsolicited packet at `address` that satisfies `match`.
    public func awaitNotification(at address: FunctionAddress, deadline: Duration,
                                  where match: @escaping @Sendable (BMAPPacket) -> Bool)
        async throws(TransportError) -> BMAPPacket {
        try await hub.next(at: address, deadline: deadline, where: match)
    }

    private func reply(to packet: BMAPPacket, deadline: Duration) async throws(TransportError) -> BMAPPacket {
        try gate(packet.address)
        let response = try await correlator.send(BMAPRequest(packet: packet, deadline: deadline))
        guard let reply = response.reply else { throw .timeout(packet.address) }
        return reply
    }

    private func gate(_ address: FunctionAddress) throws(TransportError) {
        guard capabilities.supports(address) else { throw .unsupported(address) }
    }
}
