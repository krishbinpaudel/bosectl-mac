/// Which product this is, from the Bluetooth Device ID (PnP) SDP record.
public struct ProductIdentity: Hashable, Sendable, Codable, CustomStringConvertible {
    /// Bluetooth SIG company identifier for Bose Corporation.
    public static let boseVendorID: UInt16 = 0x009E

    public var vendorID: UInt16
    public var productID: UInt16

    public init(vendorID: UInt16, productID: UInt16) {
        self.vendorID = vendorID
        self.productID = productID
    }

    public var isBose: Bool { vendorID == Self.boseVendorID }

    public var description: String {
        "vendor 0x\(String(vendorID, radix: 16, uppercase: true)) product 0x\(String(productID, radix: 16, uppercase: true))"
    }
}
