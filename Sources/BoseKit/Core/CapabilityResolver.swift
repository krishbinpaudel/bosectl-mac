import BMAP
import BoseTransport

/// Decoder for the device's function-block listing (0.2).
///
/// Verified on a QC 2 (0x4083): `87 cc 23 ff` is one big-endian number whose
/// bit `n` marks block `n`. Each set bit's block answered a GET as present
/// and each clear bit's block answered "unsupported block", 31 of 31
/// (docs/devices/probe-1795234350.json). Blocks don't list their functions:
/// function 0 is a version string and function 1 is block-specific.
public enum FunctionBlockListing {
    /// Address listing supported function blocks.
    public static let blocksAddress = FunctionAddress(0, 2)
    /// Firmware update. Never queried, never written.
    public static let excludedBlock: UInt8 = 3

    public static func decode(_ payload: [UInt8]) throws(DecodeError) -> Set<UInt8> {
        var members: Set<UInt8> = []
        for (byteIndex, byte) in payload.reversed().enumerated() {
            for bit in 0..<8 where byte & (1 << bit) != 0 {
                let member = byteIndex * 8 + bit
                guard member <= Int(UInt8.max) else {
                    throw DecodeError(address: blocksAddress, offset: payload.count - 1 - byteIndex,
                                      reason: "block \(member) out of range")
                }
                members.insert(UInt8(member))
            }
        }
        return members
    }
}

/// Works out which BMAP functions the connected device supports (spec §10.2).
public enum CapabilityResolver {
    /// - Known product: the profile's seed, which lists what has been
    ///   verified on that product.
    /// - Unknown product: a read-only `get` sweep of every address a feature
    ///   could use, skipping blocks the device's listing says it lacks.
    ///
    /// Only `get` is sent, so resolution never changes device state.
    public static func resolve(correlator: RequestCorrelator, profile: ProductProfile,
                               knownProduct: Bool, sweepAddresses: Set<FunctionAddress>) async -> CapabilitySet {
        if knownProduct {
            return CapabilitySet(addresses: profile.seedCapabilities, source: .seed)
        }
        guard let blocks = await listedBlocks(correlator) else {
            return CapabilitySet(addresses: await sweep(correlator, sweepAddresses), source: .sweep)
        }
        let candidates = sweepAddresses.filter { blocks.contains($0.fblock) }
        return CapabilitySet(addresses: await sweep(correlator, candidates), source: .listedSweep)
    }

    /// The blocks the device lists, or nil if it doesn't provide a listing.
    static func listedBlocks(_ correlator: RequestCorrelator) async -> Set<UInt8>? {
        guard let listing = await read(correlator, FunctionBlockListing.blocksAddress), !listing.isEmpty,
              let blocks = try? FunctionBlockListing.decode(listing), !blocks.isEmpty else { return nil }
        return blocks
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
