import BMAP
import BoseTransport

/// Connect to two source devices at once.
public struct Multipoint: Feature {
    public struct State: Sendable, Equatable {
        public var enabled: Bool
        public init(enabled: Bool) { self.enabled = enabled }
    }

    static let address = FunctionAddress(1, 10)
    /// Bit 0 is the setting the write controls: a 0x4083 reads 07 when on and
    /// 06 after writing [0]. (1.x read bit 1, which stays set, so its toggle
    /// never showed "off".)
    static let enabledBit: UInt8 = 0x01

    public static let id = FeatureID(rawValue: "multipoint")
    public static let readAddresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> Multipoint? {
        capabilities.supports(address) ? Multipoint() : nil
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 1 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        try Self.decode(try await context.get(Self.address))
    }

    public func set(_ enabled: Bool, context: FeatureContext) async throws(TransportError) -> State {
        try Self.decode(try await context.setGet(Self.address, [enabled ? 1 : 0]))
    }

    static func decode(_ packet: BMAPPacket) throws(TransportError) -> State {
        try decoding { () throws(DecodeError) in
            var reader = ByteReader(packet.payload, context: packet.address)
            return State(enabled: try reader.u8() & enabledBit != 0)
        }
    }
}
