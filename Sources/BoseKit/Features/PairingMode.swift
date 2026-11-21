import BMAP
import BoseTransport

/// Puts the headphones into Bluetooth pairing mode. Write-only.
public struct PairingMode: Feature {
    public struct State: Sendable, Equatable {
        public var active: Bool
        public init(active: Bool) { self.active = active }
    }

    static let address = FunctionAddress(4, 8)

    public static let id = FeatureID(rawValue: "pairingMode")
    public static let readAddresses: Set<FunctionAddress> = []
    public static let addresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> PairingMode? {
        capabilities.supports(address) ? PairingMode() : nil
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 4 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State { State(active: false) }

    public func enter(context: FeatureContext) async throws(TransportError) -> State {
        _ = try await context.start(Self.address, [0x01])
        return State(active: true)
    }
}
