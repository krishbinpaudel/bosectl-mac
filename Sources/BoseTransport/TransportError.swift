import BMAP

public enum TransportError: Error, Equatable, Sendable {
    /// No channel is open.
    case notOpen
    /// The link closed (peer went away, user turned the headphones off, …).
    case linkClosed(String)
    /// The underlying write returned a non-success status.
    case writeFailed(Int32)
    /// No terminal reply arrived before the deadline.
    case timeout(FunctionAddress)
    /// The device answered with an `error` operator.
    case device(DeviceErrorCode, FunctionAddress)
    /// The channel could not be opened.
    case openFailed(String)
    /// Refused locally: the address is not in the session's capability set.
    case unsupported(FunctionAddress)
    /// A reply arrived but its payload could not be decoded.
    case malformed(DecodeError)

    /// True when the failure means the function does not exist on this device.
    public var meansUnsupported: Bool {
        switch self {
        case .unsupported: true
        case .device(let code, _): code.meansUnsupported
        default: false
        }
    }
}
