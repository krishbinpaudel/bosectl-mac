import BMAP
import BoseTransport

/// Bose Immersive Audio (spatial audio): off, fixed to the room ("still"),
/// or following your head ("motion").
///
/// Lives in byte 2 of 31.10, the headphones' current sound settings
/// (byte 0 is the noise-cancelling level). Writing 31.10 changes the live
/// settings; when they stop matching a saved mode, 31.3 reports no mode.
/// Evidence: a 0x4083 read 0a 00 00 00 01 / …01… / …02… for Off / Still / Motion,
/// and setGet with byte 2 changed applied it.
public struct ImmersiveAudio: Feature {
    public enum Setting: UInt8, Sendable, CaseIterable {
        case off = 0
        case still = 1
        case motion = 2
    }

    public struct State: Sendable, Equatable {
        public var setting: Setting
        public init(setting: Setting) { self.setting = setting }
    }

    static let address = FunctionAddress(31, 10)
    static let settingOffset = 2

    public static let id = FeatureID(rawValue: "immersiveAudio")
    public static let readAddresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> ImmersiveAudio? {
        capabilities.supports(address) ? ImmersiveAudio() : nil
    }

    public var refreshPolicy: RefreshPolicy { .liveWhileWatching }
    public var loadPriority: Int { 1 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        let packet = try await context.get(Self.address)
        return try decoding { () throws(DecodeError) in try Self.decode(packet) }
    }

    /// Changes only the immersive byte, keeping the rest of the live settings.
    public func set(_ setting: Setting, context: FeatureContext) async throws(TransportError) -> State {
        let reply = try await context.modify(Self.address) { payload throws(DecodeError) in
            guard payload.count > Self.settingOffset else {
                throw DecodeError(address: Self.address, offset: payload.count, reason: "settings too short")
            }
            var updated = payload
            updated[Self.settingOffset] = setting.rawValue
            return updated
        }
        return try decoding { () throws(DecodeError) in try Self.decode(reply) }
    }

    static func decode(_ packet: BMAPPacket) throws(DecodeError) -> State {
        var reader = ByteReader(packet.payload, context: packet.address)
        try reader.skip(settingOffset)
        let raw = try reader.u8()
        guard let setting = Setting(rawValue: raw) else {
            throw DecodeError(address: packet.address, offset: settingOffset, reason: "unknown immersive setting \(raw)")
        }
        return State(setting: setting)
    }
}
