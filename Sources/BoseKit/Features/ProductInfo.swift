import BMAP
import BoseTransport
import Foundation

/// Product name and firmware version.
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
}

