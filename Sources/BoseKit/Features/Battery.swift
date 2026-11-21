import BMAP
import BoseTransport

/// Battery level and charging state.
public struct Battery: Feature {
    public struct State: Sendable, Equatable {
        /// 0…100.
        public var percent: Int
        public var charging: Bool

        public init(percent: Int, charging: Bool) {
            self.percent = percent
            self.charging = charging
        }
    }

    static let levelAddress = FunctionAddress(2, 2)
    /// While the panel is open, so plugging in shows up quickly. With the
    /// panel closed the scheduler stretches this to five minutes.
    static let refreshInterval: Duration = .seconds(15)

    public static let id = FeatureID(rawValue: "battery")
    /// The level plus every known charging address (for the unknown-product sweep).
    public static let readAddresses: Set<FunctionAddress> = Set([levelAddress] + chargingAddresses)

    /// The charging address to read, if this device has the profile's one.
    private let chargingAddress: FunctionAddress?

    /// Every address a Bose product is known to report charging on, oldest first.
    static let chargingAddresses = [FunctionAddress(2, 3), FunctionAddress(2, 5)]

    /// Charging comes from the profile's address; a product without a profile
    /// (or whose profile's address it lacks) uses whichever known one it has.
    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> Battery? {
        guard capabilities.supports(levelAddress) else { return nil }
        let candidates = [profile.chargingAddress] + chargingAddresses
        return Battery(chargingAddress: candidates.first(where: capabilities.supports))
    }

    public var refreshPolicy: RefreshPolicy { .periodic(Self.refreshInterval) }
    public var loadPriority: Int { 0 }
    public var notificationAddresses: Set<FunctionAddress> {
        chargingAddress.map { [Self.levelAddress, $0] } ?? [Self.levelAddress]
    }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        let level = try await context.get(Self.levelAddress)
        let percent = try decoding { () throws(DecodeError) in try Self.percent(from: level) }
        var charging = false
        if let chargingAddress {
            do {
                charging = try Self.charging(from: try await context.get(chargingAddress))
            } catch let error where error.meansUnsupported {
                charging = false
            }
        }
        return State(percent: percent, charging: charging)
    }

    public func reduce(_ state: State, notification packet: BMAPPacket) -> State? {
        var next = state
        switch packet.address {
        case Self.levelAddress:
            guard let percent = try? Self.percent(from: packet) else { return nil }
            next.percent = percent
        case chargingAddress:
            guard let charging = try? Self.charging(from: packet) else { return nil }
            next.charging = charging
        default:
            return state
        }
        return next
    }

    static func percent(from packet: BMAPPacket) throws(DecodeError) -> Int {
        var reader = ByteReader(packet.payload, context: packet.address)
        return min(Int(try reader.u8()), 100)
    }

    static func charging(from packet: BMAPPacket) throws(TransportError) -> Bool {
        try decoding { () throws(DecodeError) in
            var reader = ByteReader(packet.payload, context: packet.address)
            return try reader.u8() != 0
        }
    }
}
