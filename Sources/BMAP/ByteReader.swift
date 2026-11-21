/// A decoding failure, located precisely enough to act on from a log line.
public struct DecodeError: Error, Equatable, Sendable {
    public let address: FunctionAddress
    public let offset: Int
    public let reason: String

    public init(address: FunctionAddress, offset: Int, reason: String) {
        self.address = address
        self.offset = offset
        self.reason = reason
    }
}

/// Bounds-checked forward cursor over a payload. Feature decoders use this
/// instead of indexing raw arrays, so a short payload throws instead of trapping.
public struct ByteReader: Sendable {
    private let bytes: [UInt8]
    private let context: FunctionAddress
    private var offset = 0

    public init(_ bytes: [UInt8], context: FunctionAddress) {
        self.bytes = bytes
        self.context = context
    }

    public var remaining: Int { bytes.count - offset }

    public mutating func u8() throws(DecodeError) -> UInt8 {
        try require(1)
        defer { offset += 1 }
        return bytes[offset]
    }

    public mutating func i8() throws(DecodeError) -> Int8 {
        Int8(bitPattern: try u8())
    }

    public mutating func bytes(_ count: Int) throws(DecodeError) -> [UInt8] {
        try require(count)
        defer { offset += count }
        return Array(bytes[offset..<(offset + count)])
    }

    public mutating func skip(_ count: Int) throws(DecodeError) {
        try require(count)
        offset += count
    }

    public mutating func address() throws(DecodeError) -> BluetoothAddress {
        let raw = try bytes(BluetoothAddress.length)
        // `bytes(6)` guarantees six bytes, so construction cannot fail.
        return BluetoothAddress(bytes: raw)!
    }

    /// The byte at `offset` positions past the cursor, without advancing.
    public func peek(at relative: Int) -> UInt8? {
        let index = offset + relative
        return bytes.indices.contains(index) ? bytes[index] : nil
    }

    /// The rest of the payload, without advancing.
    public var rest: ArraySlice<UInt8> { bytes[offset...] }

    /// Text up to the first NUL, with control bytes trimmed from both ends.
    public static func cString(_ slice: ArraySlice<UInt8>) -> String {
        var text = slice.prefix { $0 != 0 }
        while let first = text.first, first < 0x20 { text = text.dropFirst() }
        while let last = text.last, last < 0x20 { text = text.dropLast() }
        return String(decoding: text, as: UTF8.self)
    }

    private func require(_ count: Int) throws(DecodeError) {
        guard count >= 0, remaining >= count else {
            throw DecodeError(address: context, offset: offset,
                              reason: "need \(count) byte(s), \(remaining) remaining")
        }
    }
}

/// Append-only payload builder, the mirror of `ByteReader`.
public struct ByteWriter: Sendable {
    public private(set) var bytes: [UInt8] = []

    public init() {}

    public mutating func u8(_ value: UInt8) { bytes.append(value) }
    public mutating func i8(_ value: Int8) { bytes.append(UInt8(bitPattern: value)) }
    public mutating func address(_ value: BluetoothAddress) { bytes.append(contentsOf: value.bytes) }
}
