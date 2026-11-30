import BMAP
import BoseTransport

/// Turns the headphones off after a while unused. 0 means never.
///
/// Two layouts of the minutes, both written back the way they were read:
/// - Newer headphones (captured on a 0x4083): three bytes, minutes as a
///   little-endian u16 then a byte that has always read 0. Never `00 00 00`,
///   20 min `14 00 00`, 3 h `b4 00 00`. A setGet with the same layout works.
/// - QC35-era headphones: one byte of minutes (based-connect).
public struct AutoOff: Feature {
    public struct State: Sendable, Equatable {
        public var minutes: Int
        /// The bytes as last read, so a write keeps the device's layout and
        /// any trailing bytes we don't understand.
        var raw: [UInt8]

        init(raw: [UInt8]) {
            self.raw = raw
            minutes = switch raw.count {
            case 0: 0
            case 1: Int(raw[0])
            default: Int(raw[0]) | Int(raw[1]) << 8
            }
        }
    }

    static let address = FunctionAddress(1, 4)
    /// What the Bose app offers, in minutes; 0 is Never.
    public static let choices = [0, 5, 20, 40, 60, 180]

    public static let id = FeatureID(rawValue: "autoOff")
    public static let readAddresses: Set<FunctionAddress> = [address]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> AutoOff? {
        capabilities.supports(address) ? AutoOff() : nil
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 2 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        State(raw: try await context.get(Self.address).payload)
    }

    public func set(_ minutes: Int, from current: State, context: FeatureContext) async throws(TransportError) -> State {
        guard Self.choices.contains(minutes) else {
            throw .malformed(DecodeError(address: Self.address, offset: 0, reason: "auto-off \(minutes) min"))
        }
        let payload: [UInt8] = if current.raw.count <= 1 {
            [UInt8(minutes)]
        } else {
            [UInt8(minutes & 0xFF), UInt8(minutes >> 8)] + current.raw.dropFirst(2)
        }
        return State(raw: try await context.setGet(Self.address, payload).payload)
    }
}
