import BMAP
import BoseTransport

/// Turns the headphones off. Write-only; the device does not answer.
public struct Power: Feature {
    public struct State: Sendable, Equatable {
        public init() {}
    }

    static let address = FunctionAddress(7, 4)

    public static let id = FeatureID(rawValue: "power")
    public static let readAddresses: Set<FunctionAddress> = []
    public static let addresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> Power? {
        capabilities.supports(address) ? Power() : nil
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 4 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State { State() }

    public func powerOff(context: FeatureContext) async throws(TransportError) {
        _ = try await context.start(Self.address, [0x00], completion: .noReply)
    }
}
