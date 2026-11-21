import BMAP

/// An immutable view of a device session, published on every change.
public struct DeviceSnapshot: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case connecting
        case discovering
        case ready
        case closed(reason: String)
    }

    public var phase: Phase
    public var identity: ProductIdentity?
    public var profileName: String
    public var capabilities: CapabilitySet?
    /// Features instantiated for this device, loaded or not.
    public var activeFeatures: Set<FeatureID>
    var states: [FeatureID: AnyFeatureState]

    public init(phase: Phase, identity: ProductIdentity?, profileName: String,
                capabilities: CapabilitySet? = nil, activeFeatures: Set<FeatureID> = [],
                states: [FeatureID: AnyFeatureState] = [:]) {
        self.phase = phase
        self.identity = identity
        self.profileName = profileName
        self.capabilities = capabilities
        self.activeFeatures = activeFeatures
        self.states = states
    }

    /// The feature's last known state, or nil if inactive or not yet loaded.
    public subscript<F: Feature>(_ feature: F.Type) -> F.State? {
        states[F.id]?.value as? F.State
    }

    public func has<F: Feature>(_ feature: F.Type) -> Bool { activeFeatures.contains(F.id) }

    /// A copy with `state` stored for `F` (for previews and tests).
    public func setting<F: Feature>(_ feature: F.Type, _ state: F.State) -> DeviceSnapshot {
        var copy = self
        copy.activeFeatures.insert(F.id)
        copy.states[F.id] = AnyFeatureState(state)
        return copy
    }
}

/// Type-erased, comparable feature state.
public struct AnyFeatureState: Sendable, Equatable {
    let value: any Sendable
    private let isEqual: @Sendable (any Sendable) -> Bool

    public init<S: Sendable & Equatable>(_ value: S) {
        self.value = value
        self.isEqual = { other in (other as? S) == value }
    }

    public static func == (lhs: AnyFeatureState, rhs: AnyFeatureState) -> Bool {
        lhs.isEqual(rhs.value)
    }
}
