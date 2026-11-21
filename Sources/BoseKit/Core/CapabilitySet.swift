import BMAP

/// The BMAP functions a connected device supports, and how we learned that.
/// Writes are only ever sent to addresses in this set.
public struct CapabilitySet: Sendable, Equatable, Codable {
    public enum Source: String, Sendable, Codable {
        /// Reported by the device's function-block listing.
        case discovered
        /// The product profile's seed; discovery was unavailable.
        case seed
        /// Seed and discovery combined (known product).
        case seedPlusDiscovered
        /// Read-only probe of known feature addresses (unknown product).
        case sweep
    }

    public var addresses: Set<FunctionAddress>
    public var source: Source

    public init(addresses: Set<FunctionAddress>, source: Source) {
        self.addresses = addresses
        self.source = source
    }

    public func supports(_ address: FunctionAddress) -> Bool { addresses.contains(address) }
    public func supportsAll(_ required: Set<FunctionAddress>) -> Bool { required.isSubset(of: addresses) }
}
