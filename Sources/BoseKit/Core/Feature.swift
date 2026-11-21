import BMAP
import BoseTransport

public struct FeatureID: Hashable, Sendable, RawRepresentable, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }
}

/// How a feature's state stays current.
public enum RefreshPolicy: Sendable, Equatable {
    /// The device pushes changes as notifications.
    case notified
    /// Re-read on this interval while someone is watching.
    case periodic(Duration)
    /// Re-read when the user opens the panel or asks.
    case onDemand

    /// For settings the user can change on the headphones themselves (mode,
    /// noise cancelling, Immersive Audio) on products that don't announce
    /// those changes: re-read every two seconds, only while the panel is open.
    public static let liveWhileWatching: RefreshPolicy = .periodic(.seconds(2))
}

/// One device capability: its addresses, how to read its state, and how
/// notifications change that state. Commands are methods on the conforming
/// type that take a `FeatureContext` and return the new state.
///
/// Adding a feature = one new conforming type + one line in `FeatureRegistry`.
public protocol Feature: Sendable {
    associatedtype State: Sendable & Equatable

    static var id: FeatureID { get }
    /// Addresses read when loading.
    static var readAddresses: Set<FunctionAddress> { get }
    /// Every address the feature reads or writes. The capability sweep for
    /// unknown products probes each with a harmless GET. Defaults to
    /// `readAddresses`.
    static var addresses: Set<FunctionAddress> { get }
    /// Returns nil when the device lacks what this feature requires.
    static func make(capabilities: CapabilitySet, profile: ProductProfile) -> Self?

    var refreshPolicy: RefreshPolicy { get }
    /// Lower loads first after connecting.
    var loadPriority: Int { get }
    /// Notifications at these addresses are routed to `reduce`.
    var notificationAddresses: Set<FunctionAddress> { get }

    func load(_ context: FeatureContext) async throws(TransportError) -> State
    /// Re-reads state that may have changed. Defaults to `load`; features
    /// whose full load is expensive and mostly static override it.
    func refresh(_ state: State, context: FeatureContext) async throws(TransportError) -> State
    /// The new state after a notification, or nil to request a reload.
    func reduce(_ state: State, notification: BMAPPacket) -> State?
}

public extension Feature {
    static var addresses: Set<FunctionAddress> { readAddresses }
    var notificationAddresses: Set<FunctionAddress> { [] }
    func refresh(_ state: State, context: FeatureContext) async throws(TransportError) -> State {
        try await load(context)
    }
    func reduce(_ state: State, notification: BMAPPacket) -> State? { nil }
}

/// Decoding helper shared by feature decoders: wraps `DecodeError` for
/// `throws(TransportError)` call sites.
func decoding<T>(_ body: () throws(DecodeError) -> T) throws(TransportError) -> T {
    do { return try body() } catch { throw .malformed(error) }
}

