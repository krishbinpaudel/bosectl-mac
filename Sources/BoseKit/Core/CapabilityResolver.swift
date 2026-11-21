import BMAP
import BoseTransport

/// Decoder for the device's function-block listing.
///
/// UNVERIFIED FORMAT: assumed to be a little-endian bitmask where bit `n` of
/// byte `n / 8` marks block (or function) `n` as supported. The `bose-probe`
/// dump for each product is the evidence that confirms or corrects this.
public enum FunctionBlockListing {
    /// Address listing supported function blocks.
    public static let blocksAddress = FunctionAddress(0, 2)
    /// Function within each block that lists that block's functions.
    public static let functionsInBlock: UInt8 = 1
    /// Firmware update. Never queried, never written.
    public static let excludedBlock: UInt8 = 3
    /// Whether `decode` has been confirmed against a real device's dump.
    /// Until then the app does not use the listing at all: known products use
    /// their seed and unknown products the read-only sweep. `bose-probe`
    /// still records the raw listing so it can be verified.
    public static let isVerified = false

    public static func decode(_ payload: [UInt8]) throws(DecodeError) -> Set<UInt8> {
        var members: Set<UInt8> = []
        for (byteIndex, byte) in payload.enumerated() {
            for bit in 0..<8 where byte & (1 << bit) != 0 {
                let member = byteIndex * 8 + bit
                guard member <= Int(UInt8.max) else {
                    throw DecodeError(address: blocksAddress, offset: byteIndex, reason: "member \(member) out of range")
                }
                members.insert(UInt8(member))
            }
        }
        return members
    }
}

/// Works out which BMAP functions the connected device supports (spec §10.2).
public enum CapabilityResolver {
    /// - Known product: seed ∪ discovered. The union, rather than letting
    ///   discovery replace the seed, means an unverified listing decoder can
    ///   only add capabilities, never remove features that are known to work.
    /// - Unknown product: discovered, else a read-only `get` sweep.
    ///
    /// Only `get` is sent, so resolution never changes device state.
    public static func resolve(correlator: RequestCorrelator, profile: ProductProfile,
                               knownProduct: Bool, sweepAddresses: Set<FunctionAddress>,
                               trustListing: Bool = FunctionBlockListing.isVerified) async -> CapabilitySet {
        let discovered = trustListing ? await discover(correlator) : nil

        if knownProduct {
            guard let discovered else {
                return CapabilitySet(addresses: profile.seedCapabilities, source: .seed)
            }
            return CapabilitySet(addresses: profile.seedCapabilities.union(discovered), source: .seedPlusDiscovered)
        }

        if let discovered, !discovered.isEmpty {
            return CapabilitySet(addresses: discovered, source: .discovered)
        }
        return CapabilitySet(addresses: await sweep(correlator, sweepAddresses), source: .sweep)
    }

    /// Function-block listing, or nil if the device doesn't provide one.
    static func discover(_ correlator: RequestCorrelator) async -> Set<FunctionAddress>? {
        guard let listing = await read(correlator, FunctionBlockListing.blocksAddress),
              let blocks = try? FunctionBlockListing.decode(listing) else { return nil }

        var addresses: Set<FunctionAddress> = []
        for block in blocks.sorted() where block != FunctionBlockListing.excludedBlock {
            let address = FunctionAddress(block, FunctionBlockListing.functionsInBlock)
            guard let payload = await read(correlator, address),
                  let functions = try? FunctionBlockListing.decode(payload) else { continue }
            for function in functions { addresses.insert(FunctionAddress(block, function)) }
        }
        return addresses
    }

    static func sweep(_ correlator: RequestCorrelator, _ candidates: Set<FunctionAddress>) async -> Set<FunctionAddress> {
        var supported: Set<FunctionAddress> = []
        let ordered = candidates
            .filter { $0.fblock != FunctionBlockListing.excludedBlock }
            .sorted { ($0.fblock, $0.function) < ($1.fblock, $1.function) }
        for address in ordered where await exists(correlator, address) {
            supported.insert(address)
        }
        return supported
    }

    /// Whether a plain GET shows the function exists. Some functions need a
    /// payload or a different operator; the device then answers "invalid
    /// data", "operator not supported" or similar, which still proves the
    /// function is there. Only "unsupported block/function" (or silence)
    /// means it isn't.
    static func exists(_ correlator: RequestCorrelator, _ address: FunctionAddress) async -> Bool {
        let request = BMAPRequest(packet: BMAPPacket(address: address, op: .get))
        do {
            _ = try await correlator.send(request)
            return true
        } catch .device(.unsupportedBlock, _), .device(.unsupportedFunction, _) {
            return false
        } catch .device {
            return true
        } catch {
            return false
        }
    }

    private static func read(_ correlator: RequestCorrelator, _ address: FunctionAddress) async -> [UInt8]? {
        let request = BMAPRequest(packet: BMAPPacket(address: address, op: .get))
        guard let response = try? await correlator.send(request) else { return nil }
        return response.reply?.payload
    }
}
