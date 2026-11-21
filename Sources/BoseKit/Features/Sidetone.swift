import BMAP
import BoseTransport

/// Hearing your own voice during calls. Levels 0 (off) … 3 (high).
public struct Sidetone: Feature {
    public struct State: Sendable, Equatable {
        public var level: Int
        public init(level: Int) { self.level = level }
    }

    static let address = FunctionAddress(1, 11)
    public static let levels = 0...3

    public static let id = FeatureID(rawValue: "sidetone")
    public static let readAddresses: Set<FunctionAddress> = [address]

    private let enableByte: Bool

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> Sidetone? {
        guard capabilities.supports(address) else { return nil }
        return Sidetone(enableByte: profile.quirks.contains(.sidetoneRequiresEnableByte))
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 2 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        Self.decode(try await context.get(Self.address))
    }

    public func set(_ level: Int, context: FeatureContext) async throws(TransportError) -> State {
        guard Self.levels.contains(level) else {
            throw .malformed(DecodeError(address: Self.address, offset: 0, reason: "sidetone level \(level)"))
        }
        let raw = UInt8(level)
        return Self.decode(try await context.setGet(Self.address, enableByte ? [0x01, raw] : [raw]))
    }

    /// Layout: `[enabled, level]`; a one-byte reply means off.
    static func decode(_ packet: BMAPPacket) -> State {
        State(level: packet.payload.count >= 2 ? Int(packet.payload[1]) : 0)
    }
}
