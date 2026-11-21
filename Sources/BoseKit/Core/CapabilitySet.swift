import BMAP

/// The BMAP functions a connected device supports, and how we learned that.
/// Writes are only ever sent to addresses in this set.
public struct CapabilitySet: Sendable, Equatable, Codable {
    public enum Source: String, Sendable, Codable {
        /// The product profile's seed (known product).
        case seed
        /// Read-only probe of known feature addresses, limited to the blocks
        /// the device lists as present (unknown product).
        case listedSweep
        /// Read-only probe of every known feature address; the device gave
        /// no block listing (unknown product).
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
