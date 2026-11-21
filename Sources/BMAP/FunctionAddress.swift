/// Identifies one BMAP function: a function block and a function within it.
///
/// Written as `fblock.function`, e.g. `31.3` is the current audio mode.
public struct FunctionAddress: Hashable, Sendable, Codable, CustomStringConvertible {
    public let fblock: UInt8
    public let function: UInt8

    public init(_ fblock: UInt8, _ function: UInt8) {
        self.fblock = fblock
        self.function = function
    }

    public var description: String { "\(fblock).\(function)" }
}

/// BMAP operator, carried in the low nibble of the flags byte.
public enum BMAPOperator: UInt8, Sendable, Codable {
    case set = 0
    case get = 1
    case setGet = 2
    case status = 3
    case error = 4
    case start = 5
    case result = 6
    case processing = 7

    /// Operators that conclude a request/response exchange.
    public var isTerminal: Bool {
        switch self {
        case .status, .error, .result: true
        case .set, .get, .setGet, .start, .processing: false
        }
    }
}
