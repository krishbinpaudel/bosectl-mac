/// Error codes carried in byte 0 of an `error` operator payload.
public enum DeviceErrorCode: Equatable, Hashable, Sendable {
    case unknown
    case badLength
    case checksum
    case unsupportedBlock
    case unsupportedFunction
    case operatorNotSupported
    case invalidData
    case dataUnavailable
    case temporaryFailure
    case timeout
    case invalidState
    case deviceNotFound
    case deviceBusy
    case invalidTransition
    case insecureTransport
    case other(UInt8)

    public init(rawValue: UInt8) {
        self = switch rawValue {
        case 0: .unknown
        case 1: .badLength
        case 2: .checksum
        case 3: .unsupportedBlock
        case 4: .unsupportedFunction
        case 5: .operatorNotSupported
        case 6: .invalidData
        case 7: .dataUnavailable
        case 8: .temporaryFailure
        case 9: .timeout
        case 10: .invalidState
        case 11: .deviceNotFound
        case 12: .deviceBusy
        case 15: .invalidTransition
        case 20: .insecureTransport
        default: .other(rawValue)
        }
    }

    public var rawValue: UInt8 {
        switch self {
        case .unknown: 0
        case .badLength: 1
        case .checksum: 2
        case .unsupportedBlock: 3
        case .unsupportedFunction: 4
        case .operatorNotSupported: 5
        case .invalidData: 6
        case .dataUnavailable: 7
        case .temporaryFailure: 8
        case .timeout: 9
        case .invalidState: 10
        case .deviceNotFound: 11
        case .deviceBusy: 12
        case .invalidTransition: 15
        case .insecureTransport: 20
        case .other(let raw): raw
        }
    }

    /// True when the device is saying "this function does not exist here",
    /// as opposed to a transient or state-dependent failure.
    public var meansUnsupported: Bool {
        switch self {
        case .unsupportedBlock, .unsupportedFunction, .operatorNotSupported: true
        default: false
        }
    }
}
