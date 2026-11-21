import BMAP
import BoseTransport

/// Adjustable noise cancelling: on/off and a strength from 0 (least, the
/// Aware end) to 10 (most).
///
/// Part of 31.10, the headphones' live sound settings: byte 0 is the device's
/// level (10 = aware … 0 = maximum cancelling, the inverse of strength) and
/// byte 4 is on/off. 1.5 mirrors the level read-only as [steps, level, …].
/// Evidence: on a 0x4083, writing byte 0 = 5 made 1.5 read 0b 05 03, and
/// writing byte 4 = 0 turned cancelling off.
public struct NoiseCancelling: Feature {
    public struct State: Sendable, Equatable {
        /// 0 (least cancelling) … `NoiseCancelling.maxStrength` (most).
        public var strength: Int
        public var enabled: Bool

        public init(strength: Int, enabled: Bool) {
            self.strength = strength
            self.enabled = enabled
        }
    }

    public static let maxStrength = 10
    static let address = FunctionAddress(31, 10)
    static let levelOffset = 0
    static let enabledOffset = 4

    public static let id = FeatureID(rawValue: "noiseCancelling")
    public static let readAddresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> NoiseCancelling? {
        capabilities.supports(address) ? NoiseCancelling() : nil
    }

    public var refreshPolicy: RefreshPolicy { .liveWhileWatching }
    public var loadPriority: Int { 1 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        let packet = try await context.get(Self.address)
        return try decoding { () throws(DecodeError) in try Self.decode(packet) }
    }

    public func set(strength: Int, context: FeatureContext) async throws(TransportError) -> State {
        let level = UInt8(Self.maxStrength - min(max(strength, 0), Self.maxStrength))
        return try await write(context) { $0[Self.levelOffset] = level }
    }

    public func set(enabled: Bool, context: FeatureContext) async throws(TransportError) -> State {
        try await write(context) { $0[Self.enabledOffset] = enabled ? 1 : 0 }
    }

    private func write(_ context: FeatureContext,
                       _ change: @escaping @Sendable (inout [UInt8]) -> Void) async throws(TransportError) -> State {
        let reply = try await context.modify(Self.address) { payload throws(DecodeError) in
            guard payload.count > Self.enabledOffset else {
                throw DecodeError(address: Self.address, offset: payload.count, reason: "settings too short")
            }
            var updated = payload
            change(&updated)
            return updated
        }
        return try decoding { () throws(DecodeError) in try Self.decode(reply) }
    }

    static func decode(_ packet: BMAPPacket) throws(DecodeError) -> State {
        var reader = ByteReader(packet.payload, context: packet.address)
        let level = Int(try reader.u8())
        try reader.skip(enabledOffset - 1)
        let enabled = try reader.u8() != 0
        return State(strength: maxStrength - min(level, maxStrength), enabled: enabled)
    }
}
