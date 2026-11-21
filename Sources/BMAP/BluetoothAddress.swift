/// A 48-bit Bluetooth device address.
public struct BluetoothAddress: Hashable, Sendable, Codable, CustomStringConvertible {
    public static let length = 6

    /// Always exactly six bytes, most significant first (display order).
    public let bytes: [UInt8]

    public init?(bytes: [UInt8]) {
        guard bytes.count == Self.length else { return nil }
        self.bytes = bytes
    }

    /// Parses `BC:87:FA:5B:FB:D7` or `bc-87-fa-5b-fb-d7`.
    public init?(string: String) {
        let parts = string.split(whereSeparator: { $0 == ":" || $0 == "-" })
        guard parts.count == Self.length else { return nil }
        var parsed: [UInt8] = []
        for part in parts {
            guard part.count == 2, let byte = UInt8(part, radix: 16) else { return nil }
            parsed.append(byte)
        }
        self.bytes = parsed
    }

    public var isZero: Bool { bytes.allSatisfy { $0 == 0 } }

    public var description: String {
        bytes.map { byte in
            let hex = String(byte, radix: 16, uppercase: true)
            return byte < 0x10 ? "0" + hex : hex
        }.joined(separator: ":")
    }
}
