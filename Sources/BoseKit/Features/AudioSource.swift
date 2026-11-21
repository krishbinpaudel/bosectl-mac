import BMAP
import BoseTransport

/// Which connected device is currently playing through the headphones.
public struct AudioSource: Feature {
    public enum Kind: Int, Sendable, Equatable {
        case none = 0
        case bluetooth = 1
        case auxiliary = 2
    }

    public struct State: Sendable, Equatable {
        public var kind: Kind
        /// The playing device, when `kind == .bluetooth`.
        public var activeAddress: BluetoothAddress?

        public init(kind: Kind, activeAddress: BluetoothAddress?) {
            self.kind = kind
            self.activeAddress = activeAddress
        }
    }

    static let address = FunctionAddress(5, 1)

    public static let id = FeatureID(rawValue: "audioSource")
    public static let readAddresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> AudioSource? {
        capabilities.supports(address) ? AudioSource() : nil
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 1 }
    public var notificationAddresses: Set<FunctionAddress> { Self.readAddresses }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        Self.decode(try await context.get(Self.address))
    }

    public func reduce(_ state: State, notification packet: BMAPPacket) -> State? {
        packet.address == Self.address ? Self.decode(packet) : state
    }

    /// Layout: `[?, ?, kind, mac×6 (bluetooth only)]`. A payload too short to
    /// carry a kind means nothing is playing.
    static func decode(_ packet: BMAPPacket) -> State {
        var reader = ByteReader(packet.payload, context: packet.address)
        guard (try? reader.skip(2)) != nil, let raw = try? reader.u8() else {
            return State(kind: .none, activeAddress: nil)
        }
        let kind = Kind(rawValue: Int(raw)) ?? .none
        let address = kind == .bluetooth ? try? reader.address() : nil
        return State(kind: kind, activeAddress: address)
    }
}
