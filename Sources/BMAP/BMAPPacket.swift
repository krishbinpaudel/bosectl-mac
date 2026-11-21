/// One BMAP packet. Wire form: `[fblock, function, flags, length, payload…]`
/// where `flags = deviceID << 6 | port << 4 | operator`.
public struct BMAPPacket: Equatable, Sendable {
    /// Largest payload the one-byte length field can describe.
    public static let maxPayload = 255
    public static let headerLength = 4

    public var address: FunctionAddress
    public var deviceID: UInt8
    public var port: UInt8
    public var op: BMAPOperator
    public var payload: [UInt8]

    public init(address: FunctionAddress, deviceID: UInt8 = 0, port: UInt8 = 0,
                op: BMAPOperator, payload: [UInt8] = []) {
        self.address = address
        self.deviceID = deviceID
        self.port = port
        self.op = op
        self.payload = payload
    }

    public func encoded() throws(BMAPEncodeError) -> [UInt8] {
        guard payload.count <= Self.maxPayload else {
            throw .payloadTooLong(payload.count)
        }
        let flags = ((deviceID & 0x03) << 6) | ((port & 0x03) << 4) | (op.rawValue & 0x0F)
        return [address.fblock, address.function, flags, UInt8(payload.count)] + payload
    }
}

public enum BMAPEncodeError: Error, Equatable, Sendable {
    case payloadTooLong(Int)
}
