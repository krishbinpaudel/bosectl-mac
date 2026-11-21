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
    static let chargingAddress = FunctionAddress(2, 3)
    static let refreshInterval: Duration = .seconds(60)

    public static let id = FeatureID(rawValue: "battery")
    public static let readAddresses: Set<FunctionAddress> = [levelAddress, chargingAddress]

    private let readsCharging: Bool

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> Battery? {
        guard capabilities.supports(levelAddress) else { return nil }
        return Battery(readsCharging: capabilities.supports(chargingAddress))
    }

    public var refreshPolicy: RefreshPolicy { .periodic(Self.refreshInterval) }
    public var loadPriority: Int { 0 }
    public var notificationAddresses: Set<FunctionAddress> { Self.readAddresses }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        let level = try await context.get(Self.levelAddress)
        let percent = try decoding { () throws(DecodeError) in try Self.percent(from: level) }
        var charging = false
        if readsCharging {
            do {
                charging = try Self.charging(from: try await context.get(Self.chargingAddress))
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
        case Self.chargingAddress:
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
