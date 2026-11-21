import BMAP
import BoseTransport

/// Noise cancelling on the QC35 family: Off, Low or High (1.6). Newer
/// products use noise-control modes (31.x) and this feature stays off there.
///
/// Format from the open-source based-connect project (QC35 / QC35 II):
/// write `[level]`, replies `[level, …]`, with 0 off, 1 high and 3 low. Not
/// yet confirmed on hardware by this project; `bose-probe` on a QC35 is the check.
public struct ClassicNoiseCancelling: Feature {
    public enum Level: UInt8, Sendable, CaseIterable {
        case off = 0
        case high = 1
        case low = 3
    }

    public struct State: Sendable, Equatable {
        public var level: Level
        public init(level: Level) { self.level = level }
    }

    static let address = FunctionAddress(1, 6)
    /// Present on products with the newer noise controls.
    static let newerControls: Set<FunctionAddress> = [FunctionAddress(31, 3), FunctionAddress(31, 10)]

    public static let id = FeatureID(rawValue: "classicNoiseCancelling")
    public static let readAddresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> ClassicNoiseCancelling? {
        guard capabilities.supports(address), capabilities.addresses.isDisjoint(with: newerControls) else { return nil }
        return ClassicNoiseCancelling()
    }

    public var refreshPolicy: RefreshPolicy { .liveWhileWatching }
    public var loadPriority: Int { 1 }
    public var notificationAddresses: Set<FunctionAddress> { [Self.address] }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        try Self.decode(try await context.get(Self.address))
    }

    public func set(_ level: Level, context: FeatureContext) async throws(TransportError) -> State {
        try Self.decode(try await context.setGet(Self.address, [level.rawValue]))
    }

    public func reduce(_ state: State, notification packet: BMAPPacket) -> State? {
        guard packet.address == Self.address else { return state }
        return try? Self.decode(packet)
    }

    static func decode(_ packet: BMAPPacket) throws(TransportError) -> State {
        try decoding { () throws(DecodeError) in
            var reader = ByteReader(packet.payload, context: packet.address)
            let raw = try reader.u8()
            guard let level = Level(rawValue: raw) else {
                throw DecodeError(address: packet.address, offset: 0, reason: "noise cancelling level \(raw)")
            }
            return State(level: level)
        }
    }
}
