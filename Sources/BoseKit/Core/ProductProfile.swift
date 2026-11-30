import BMAP

/// What discovery cannot tell us about a product. Profiles are data: adding a
/// product means adding an entry here, not a code path.
public struct ProductProfile: Sendable {
    public enum Quirk: Sendable, Hashable {
        /// Sidetone writes are `[0x01, level]` rather than `[level]`.
        case sidetoneRequiresEnableByte
    }

    /// How this product lays out a mode record (31.6). Bytes 0 (index) and
    /// 6..<38 (name) are common; the rest varies by product.
    public struct ModeRecordLayout: Sendable, Equatable {
        /// Fixed CNC byte offset, or nil for the 1.x rule (38 when the record
        /// is ≥ 48 bytes, else 42).
        public var cncOffset: Int?
        /// Byte 2 holds the mode type; 0 marks an unconfigured slot.
        public var skipsUntypedSlots: Bool

        public static let legacy = ModeRecordLayout(cncOffset: nil, skipsUntypedSlots: false)
        /// QC 2 (0x4083) and later: CNC at byte 42, typeless slots are placeholders.
        public static let typedSlots = ModeRecordLayout(cncOffset: 42, skipsUntypedSlots: true)

        public init(cncOffset: Int?, skipsUntypedSlots: Bool) {
            self.cncOffset = cncOffset
            self.skipsUntypedSlots = skipsUntypedSlots
        }
    }

    public var identity: ProductIdentity?
    public var displayName: String
    /// A few letters for the menu bar, beside the headphones icon ("QC2").
    /// Nil for products bosectl doesn't know by name.
    public var shortName: String?
    /// RFCOMM channels to try after the advertised Serial Port channel.
    public var preferredChannels: [UInt8]
    /// Capabilities assumed for this product when discovery is unavailable.
    public var seedCapabilities: Set<FunctionAddress>
    public var eqBandNames: [Int: String]
    public var defaultModeNames: [Int: String]
    /// Nil: work it out from the records (see `NoiseModes.detectLayout`).
    public var modeRecordLayout: ModeRecordLayout?
    /// Where the product reports charging: 2.3 on older models, 2.5 on 0x4083.
    public var chargingAddress: FunctionAddress
    public var quirks: Set<Quirk>

    public init(identity: ProductIdentity?, displayName: String, shortName: String? = nil, preferredChannels: [UInt8],
                seedCapabilities: Set<FunctionAddress>, eqBandNames: [Int: String],
                defaultModeNames: [Int: String], modeRecordLayout: ModeRecordLayout? = .legacy,
                chargingAddress: FunctionAddress = FunctionAddress(2, 3), quirks: Set<Quirk>) {
        self.identity = identity
        self.displayName = displayName
        self.shortName = shortName
        self.preferredChannels = preferredChannels
        self.seedCapabilities = seedCapabilities
        self.eqBandNames = eqBandNames
        self.defaultModeNames = defaultModeNames
        self.modeRecordLayout = modeRecordLayout
        self.chargingAddress = chargingAddress
        self.quirks = quirks
    }
}

public enum ProductProfiles {
    public static func profile(for identity: ProductIdentity?) -> ProductProfile {
        guard let identity else { return generic }
        return known.first { $0.identity == identity } ?? generic
    }

    public static let known: [ProductProfile] = [qcHeadphones2023, qc2Headphones]

    private static let standardEQBandNames = [0: "Bass", 1: "Mid", 2: "Treble"]
    private static let standardModeNames = [0: "Quiet", 1: "Aware", 2: "Immersion", 3: "Cinema"]

    public static let generic = ProductProfile(
        identity: nil,
        displayName: "Bose headphones",
        preferredChannels: [8, 2, 9],
        seedCapabilities: [],
        eqBandNames: standardEQBandNames,
        defaultModeNames: standardModeNames,
        modeRecordLayout: nil,
        quirks: [.sidetoneRequiresEnableByte]
    )

    /// Bose QuietComfort Headphones (2023), codename "prince".
    /// Seed: every function BoseBuddy 1.1.4 used successfully on firmware 1.0.6.
    public static let qcHeadphones2023 = ProductProfile(
        identity: ProductIdentity(vendorID: ProductIdentity.boseVendorID, productID: 0x4075),
        displayName: "Bose QC Headphones",
        shortName: "QC",
        preferredChannels: [8, 2, 9],
        seedCapabilities: [
            .init(0, 5),                                // firmware version
            .init(1, 2), .init(1, 7), .init(1, 10), .init(1, 11), // name, EQ, multipoint, sidetone
            .init(2, 2), .init(2, 3),                   // battery, charging
            .init(4, 1), .init(4, 2), .init(4, 4), .init(4, 5), .init(4, 8), // peers, pairing
            .init(5, 1),                                // audio source
            .init(7, 4),                                // power
            .init(31, 1), .init(31, 3), .init(31, 6),   // audio modes
        ],
        eqBandNames: standardEQBandNames,
        defaultModeNames: standardModeNames,
        quirks: [.sidetoneRequiresEnableByte]
    )

    /// Product 0x4083, which reports itself as "Bose QC 2 HP" (0.15).
    /// Seed: functions that answered in docs/devices/probe-*.json (firmware
    /// 10.12.14), counting "operator not supported" / "invalid data" replies as
    /// present. No charging state (2.3 is unsupported). Control on RFCOMM channel 2.
    public static let qc2Headphones = ProductProfile(
        identity: ProductIdentity(vendorID: ProductIdentity.boseVendorID, productID: 0x4083),
        displayName: "Bose QC 2 Headphones",
        shortName: "QC2",
        preferredChannels: [2, 8, 9],
        seedCapabilities: [
            .init(0, 5),                                // firmware version
            .init(1, 2), .init(1, 7), .init(1, 10), .init(1, 11), // name, EQ, multipoint, sidetone
            .init(2, 2),                                // battery
            .init(4, 1), .init(4, 2), .init(4, 4), .init(4, 5), .init(4, 8), // peers, pairing
            .init(5, 1),                                // audio source
            .init(7, 4),                                // power
            .init(31, 1), .init(31, 3), .init(31, 6),   // audio modes
            .init(31, 10),                              // live sound settings (immersive audio)
            .init(1, 9),                                // Shortcut button action
            .init(2, 5),                                // charging (2.3 is unsupported here)
            .init(1, 4),                                // Auto-Off (verified against the Bose app)
        ],
        eqBandNames: standardEQBandNames,
        defaultModeNames: standardModeNames,
        // Captured records: CNC at byte 42; slots 4–10 are typeless "None" placeholders.
        modeRecordLayout: .typedSlots,
        // Read 01 while charging, 00 otherwise (2.2 doesn't change).
        chargingAddress: FunctionAddress(2, 5),
        quirks: [.sidetoneRequiresEnableByte]
    )
}
