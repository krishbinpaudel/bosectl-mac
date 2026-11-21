import BMAP
import BoseTransport
import Foundation

/// Product name and firmware version. The name is the one the headphones
/// advertise over Bluetooth, and it can be changed.
public struct ProductInfo: Feature {
    public struct State: Sendable, Equatable {
        public var name: String
        public var firmware: String

        public init(name: String, firmware: String) {
            self.name = name
            self.firmware = firmware
        }
    }

    static let nameAddress = FunctionAddress(1, 2)
    static let firmwareAddress = FunctionAddress(0, 5)

    /// The longest name Bose products accept, in UTF-8 bytes.
    public static let maxNameBytes = 31

    public static let id = FeatureID(rawValue: "productInfo")
    public static let readAddresses: Set<FunctionAddress> = [nameAddress, firmwareAddress]

    private let fallbackName: String
    private let capabilities: CapabilitySet

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> ProductInfo? {
        guard !capabilities.addresses.isDisjoint(with: readAddresses) else { return nil }
        return ProductInfo(fallbackName: profile.displayName, capabilities: capabilities)
    }

    public var refreshPolicy: RefreshPolicy { .onDemand }
    public var loadPriority: Int { 0 }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        var name = ""
        if capabilities.supports(Self.nameAddress) {
            // Layout: [header byte, UTF-8 name…]; observed header 0x00 on a 0x4083.
            name = ByteReader.cString(try await context.get(Self.nameAddress).payload.dropFirst())
        }
        var firmware = ""
        if capabilities.supports(Self.firmwareAddress) {
            let raw = String(decoding: try await context.get(Self.firmwareAddress).payload, as: UTF8.self)
            firmware = raw.trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines))
        }
        return State(name: name.isEmpty ? fallbackName : name, firmware: firmware)
    }

    /// Whether these headphones let the name be changed.
    public var canRename: Bool { Self.canRename(capabilities) }

    public static func canRename(_ capabilities: CapabilitySet?) -> Bool {
        capabilities?.supports(nameAddress) == true
    }

    /// Writes a new name. The headphones reply with the name they kept.
    public func rename(to name: String, from state: State,
                       context: FeatureContext) async throws(TransportError) -> State {
        guard let bytes = Self.encodedName(name) else {
            throw .malformed(DecodeError(address: Self.nameAddress, offset: 0, reason: "empty name"))
        }
        // Set: raw UTF-8, no header byte. Reply layout matches a get.
        let reply = try await context.setGet(Self.nameAddress, bytes)
        let kept = ByteReader.cString(reply.payload.dropFirst())
        var next = state
        next.name = kept.isEmpty ? String(decoding: bytes, as: UTF8.self) : kept
        return next
    }

    /// The bytes to write for `name`: trimmed, and cut to `maxNameBytes`
    /// without splitting a character. Nil when nothing is left.
    public static func encodedName(_ name: String) -> [UInt8]? {
        var trimmed = Substring(name.trimmingCharacters(in: .whitespacesAndNewlines))
        while trimmed.utf8.count > maxNameBytes { trimmed.removeLast() }
        let result = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : Array(result.utf8)
    }
}
