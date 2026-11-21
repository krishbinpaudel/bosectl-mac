import BMAP
import BoseTransport

/// Graphic EQ bands (Bass / Mid / Treble on current products).
public struct Equalizer: Feature {
    public struct Band: Identifiable, Sendable, Equatable {
        public let id: Int
        public var name: String
        public var range: ClosedRange<Int>
        public var value: Int

        public init(id: Int, name: String, range: ClosedRange<Int>, value: Int) {
            self.id = id
            self.name = name
            self.range = range
            self.value = value
        }
    }

    public struct State: Sendable, Equatable {
        public var bands: [Band]
        public init(bands: [Band]) { self.bands = bands }
    }

    static let address = FunctionAddress(1, 7)
    /// Each band: `min:i8, max:i8, current:i8, bandID:u8`.
    static let groupLength = 4

    public static let id = FeatureID(rawValue: "equalizer")
    public static let readAddresses: Set<FunctionAddress> = [address]

    private let bandNames: [Int: String]
    private let coalescer = EQWriteCoalescer()

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> Equalizer? {
        capabilities.supports(address) ? Equalizer(bandNames: profile.eqBandNames) : nil
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 2 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        let packet = try await context.get(Self.address)
        return try decoding { () throws(DecodeError) in try decode(packet) }
    }

    /// Sets one band. Rapid calls for the same band coalesce: only the most
    /// recent value is written once the in-flight write completes. A caller
    /// whose value was superseded gets the optimistic state back immediately;
    /// the caller that drove the writes gets the device's state.
    public func set(band bandID: Int, to value: Int, in state: State,
                    context: FeatureContext) async throws(TransportError) -> State {
        guard let index = state.bands.firstIndex(where: { $0.id == bandID }),
              let rawBand = UInt8(exactly: bandID) else {
            throw .malformed(DecodeError(address: Self.address, offset: 0, reason: "unknown band \(bandID)"))
        }
        let band = state.bands[index]
        let clamped = min(max(value, band.range.lowerBound), band.range.upperBound)

        let drove = try await coalescer.submit(band: bandID, value: clamped) { _, latest throws(TransportError) in
            _ = try await context.setGet(Self.address, [UInt8(bitPattern: Int8(clamping: latest)), rawBand])
        }
        if drove { return try await load(context) }
        var optimistic = state
        optimistic.bands[index].value = clamped
        return optimistic
    }

    func decode(_ packet: BMAPPacket) throws(DecodeError) -> State {
        var reader = ByteReader(packet.payload, context: packet.address)
        var bands: [Band] = []
        while reader.remaining >= Self.groupLength {
            let minimum = Int(try reader.i8())
            let maximum = Int(try reader.i8())
            let current = Int(try reader.i8())
            let id = Int(try reader.u8())
            guard maximum > minimum else { continue }
            bands.append(Band(id: id, name: bandNames[id] ?? "Band \(id)",
                              range: minimum...maximum, value: min(max(current, minimum), maximum)))
        }
        return State(bands: bands.sorted { $0.id < $1.id })
    }
}

/// Collapses bursts of writes per band (e.g. a slider drag) so the device
/// sees at most one in-flight write plus the latest pending value.
public actor EQWriteCoalescer {
    private var inFlight: Set<Int> = []
    private var pending: [Int: Int] = [:]

    public init() {}

    /// Returns true if this call performed the writes (and so saw the final
    /// value land), false if its value was handed to an in-flight writer.
    public func submit(band: Int, value: Int,
                       send: @Sendable (Int, Int) async throws(TransportError) -> Void) async throws(TransportError) -> Bool {
        pending[band] = value
        guard !inFlight.contains(band) else { return false }
        inFlight.insert(band)
        defer { inFlight.remove(band) }
        while let next = pending.removeValue(forKey: band) {
            do {
                try await send(band, next)
            } catch {
                pending[band] = nil
                throw error
            }
        }
        return true
    }
}
