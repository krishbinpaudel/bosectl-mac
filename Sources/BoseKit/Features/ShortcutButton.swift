import BMAP
import BoseTransport

/// What the headphones' Shortcut button does when pressed and held.
///
/// 1.9 layout: `[button 0x80, event 0x09, action, 0x00, …]`; the trailing
/// bytes (likely the supported actions) are kept as read. Writing the same
/// payload with byte 2 changed applies the new action.
/// Evidence: a 0x4083 read 0e / 13 / 01 / 10 while the Bose app switched the
/// action through Off / Immersive Audio / voice assistant / Spotify Tap.
public struct ShortcutButton: Feature {
    public enum Action: Sendable, Hashable {
        case off
        case immersiveAudio
        case voiceAssistant
        case spotifyTap
        /// A value we haven't identified; shown as-is, never written.
        case other(UInt8)

        public init(rawValue: UInt8) {
            self = switch rawValue {
            case 0x0E: .off
            case 0x13: .immersiveAudio
            case 0x01: .voiceAssistant
            case 0x10: .spotifyTap
            default: .other(rawValue)
            }
        }

        public var rawValue: UInt8 {
            switch self {
            case .off: 0x0E
            case .immersiveAudio: 0x13
            case .voiceAssistant: 0x01
            case .spotifyTap: 0x10
            case .other(let raw): raw
            }
        }

        /// Actions confirmed on real hardware, in the order the Bose app lists them.
        public static let known: [Action] = [.immersiveAudio, .voiceAssistant, .spotifyTap, .off]
    }

    public struct State: Sendable, Equatable {
        public var action: Action
        public init(action: Action) { self.action = action }
    }

    static let address = FunctionAddress(1, 9)
    static let actionOffset = 2

    public static let id = FeatureID(rawValue: "shortcutButton")
    public static let readAddresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> ShortcutButton? {
        capabilities.supports(address) ? ShortcutButton() : nil
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 2 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        let packet = try await context.get(Self.address)
        return try decoding { () throws(DecodeError) in try Self.decode(packet) }
    }

    public func set(_ action: Action, context: FeatureContext) async throws(TransportError) -> State {
        var payload = try await context.get(Self.address).payload
        guard payload.count > Self.actionOffset else {
            throw .malformed(DecodeError(address: Self.address, offset: payload.count, reason: "button config too short"))
        }
        payload[Self.actionOffset] = action.rawValue
        let reply = try await context.setGet(Self.address, payload)
        return try decoding { () throws(DecodeError) in try Self.decode(reply) }
    }

    static func decode(_ packet: BMAPPacket) throws(DecodeError) -> State {
        var reader = ByteReader(packet.payload, context: packet.address)
        try reader.skip(actionOffset)
        return State(action: Action(rawValue: try reader.u8()))
    }
}
