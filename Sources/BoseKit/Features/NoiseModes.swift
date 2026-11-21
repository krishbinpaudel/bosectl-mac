import BMAP
import BoseTransport

/// Noise-control modes (Quiet, Aware, user modes) and the active mode.
public struct NoiseModes: Feature {
    public struct Mode: Identifiable, Sendable, Equatable {
        public let index: Int
        public var name: String
        public var cncLevel: Int
        public var id: Int { index }

        public init(index: Int, name: String, cncLevel: Int) {
            self.index = index
            self.name = name
            self.cncLevel = cncLevel
        }
    }

    public struct State: Sendable, Equatable {
        public var modes: [Mode]
        /// nil when the device reports no active mode.
        public var current: Int?

        public init(modes: [Mode], current: Int?) {
            self.modes = modes
            self.current = current
        }
    }

    static let listAddress = FunctionAddress(31, 1)
    static let currentAddress = FunctionAddress(31, 3)
    static let recordAddress = FunctionAddress(31, 6)
    static let selectDeadline: Duration = .seconds(3)
    static let confirmDeadline: Duration = .milliseconds(1500)
    static let noMode: UInt8 = 0xFF

    // Mode record layout (31.6).
    static let recordMinimumLength = 38
    static let nameRange = 6..<38
    static let longRecordLength = 48
    static let cncOffsetLong = 38
    static let cncOffsetShort = 42
    static let slotTypeOffset = 2

    public static let id = FeatureID(rawValue: "noiseModes")
    public static let readAddresses: Set<FunctionAddress> = [currentAddress]
    public static let addresses: Set<FunctionAddress> = [currentAddress, listAddress, recordAddress]

    private let profile: ProductProfile
    private let listsModes: Bool

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> NoiseModes? {
        guard capabilities.supports(currentAddress) else { return nil }
        return NoiseModes(profile: profile, listsModes: capabilities.supports(listAddress))
    }

    public var refreshPolicy: RefreshPolicy { .liveWhileWatching }
    public var loadPriority: Int { 0 }
    public var notificationAddresses: Set<FunctionAddress> { [Self.currentAddress] }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        let current = try await readCurrent(context)
        var modes: [Mode] = []
        if listsModes {
            do {
                let response = try await context.start(Self.listAddress, [],
                                                       completion: .collect([Self.recordAddress]))
                modes = decodeModes(response.collected)
            } catch let error where Self.isListUnavailable(error) {
                modes = []
            }
        }
        if modes.isEmpty { modes = fallbackModes }
        return State(modes: modes, current: current)
    }

    /// The mode list only changes when the user edits modes, which isn't
    /// supported yet, and collecting it can take the full collect deadline;
    /// a refresh re-reads just the active mode.
    public func refresh(_ state: State, context: FeatureContext) async throws(TransportError) -> State {
        var next = state
        next.current = try await readCurrent(context)
        return next
    }

    public func reduce(_ state: State, notification packet: BMAPPacket) -> State? {
        guard packet.address == Self.currentAddress, let raw = packet.payload.first else { return nil }
        var next = state
        next.current = Self.mode(from: raw)
        return next
    }

    /// Selects `index`, then confirms by reading the active mode back.
    public func select(_ index: Int, in state: State, context: FeatureContext) async throws(TransportError) -> State {
        guard let raw = UInt8(exactly: index), raw != Self.noMode else {
            throw .malformed(DecodeError(address: Self.currentAddress, offset: 0, reason: "mode \(index) out of range"))
        }
        _ = try await context.start(Self.currentAddress, [raw, 0x00], deadline: Self.selectDeadline)
        let confirmed = try await context.readBack(Self.currentAddress, deadline: Self.confirmDeadline,
                                                   decode: Self.decodeCurrent, until: { $0 == index })
        var next = state
        next.current = confirmed
        return next
    }

    // MARK: - Decoding

    private func readCurrent(_ context: FeatureContext) async throws(TransportError) -> Int? {
        let packet = try await context.get(Self.currentAddress)
        return try decoding { () throws(DecodeError) in try Self.decodeCurrent(packet) }
    }

    @Sendable static func decodeCurrent(_ packet: BMAPPacket) throws(DecodeError) -> Int? {
        var reader = ByteReader(packet.payload, context: packet.address)
        return mode(from: try reader.u8())
    }

    static func mode(from raw: UInt8) -> Int? { raw == noMode ? nil : Int(raw) }

    private var fallbackModes: [Mode] {
        [Mode(index: 0, name: profile.defaultModeNames[0] ?? "Quiet", cncLevel: 0),
         Mode(index: 1, name: profile.defaultModeNames[1] ?? "Aware", cncLevel: 10)]
    }

    private func decodeModes(_ records: [BMAPPacket]) -> [Mode] { Self.decodeModes(records, profile: profile) }

    static func decodeModes(_ records: [BMAPPacket], profile: ProductProfile) -> [Mode] {
        let records = records.filter { $0.address == recordAddress }
        let layout = profile.modeRecordLayout ?? detectLayout(records.map(\.payload))
        var byIndex: [Int: Mode] = [:]
        for record in records {
            guard let mode = decodeRecord(record.payload, layout: layout, profile: profile) else { continue }
            byIndex[mode.index] = mode
        }
        return byIndex.values.sorted { $0.index < $1.index }
    }

    /// Returns nil for records that are too short, unused (`0xFF`), unnamed
    /// user slots (index > 1), or — where the layout says so — slots with no
    /// mode type. Unnamed built-in modes take the profile name.
    static func decodeRecord(_ bytes: [UInt8], profile: ProductProfile) -> Mode? {
        decodeRecord(bytes, layout: profile.modeRecordLayout ?? .legacy, profile: profile)
    }

    /// For a product without a profile: records that mark slots with a mode
    /// type (byte 2) use the typed layout; otherwise the legacy one.
    static func detectLayout(_ records: [[UInt8]]) -> ProductProfile.ModeRecordLayout {
        let typed = records.contains { $0.count >= recordMinimumLength && $0[0] != noMode && $0[slotTypeOffset] != 0 }
        return typed ? .typedSlots : .legacy
    }

    static func decodeRecord(_ bytes: [UInt8], layout: ProductProfile.ModeRecordLayout,
                             profile: ProductProfile) -> Mode? {
        guard bytes.count >= recordMinimumLength, bytes[0] != noMode else { return nil }
        if layout.skipsUntypedSlots, bytes[slotTypeOffset] == 0 { return nil }
        let index = Int(bytes[0])
        let name = ByteReader.cString(bytes[nameRange])
        if name.isEmpty && index > 1 { return nil }
        let cncOffset = layout.cncOffset ?? (bytes.count >= longRecordLength ? cncOffsetLong : cncOffsetShort)
        let cnc = cncOffset < bytes.count ? Int(bytes[cncOffset]) : 0
        let fallback = profile.defaultModeNames[index] ?? "Mode \(index + 1)"
        return Mode(index: index, name: name.isEmpty ? fallback : name, cncLevel: cnc)
    }

    private static func isListUnavailable(_ error: TransportError) -> Bool {
        switch error {
        case .device, .timeout, .unsupported: true
        default: false
        }
    }
}
