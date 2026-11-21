import BMAP

/// How the correlator decides a request is finished.
public enum CompletionRule: Sendable, Equatable {
    /// First packet at the request address with a terminal operator.
    case terminalReply
    /// Complete as soon as the write succeeds; the device does not answer.
    case noReply
    /// Complete on the device accepting the command: `processing` or any
    /// terminal packet at the request address. For commands whose outcome
    /// arrives later (or never) and is confirmed by reading state back.
    case accepted
    /// Like `terminalReply`, but packets at the listed addresses are gathered
    /// into `BMAPResponse.collected` meanwhile. If the deadline passes with at
    /// least one packet gathered, the request succeeds with what it has.
    case collect(Set<FunctionAddress>)
}

public struct BMAPRequest: Sendable, Equatable {
    public static let defaultDeadline: Duration = .milliseconds(2800)

    public var packet: BMAPPacket
    public var completion: CompletionRule
    public var deadline: Duration

    public init(packet: BMAPPacket, completion: CompletionRule = .terminalReply,
                deadline: Duration = BMAPRequest.defaultDeadline) {
        self.packet = packet
        self.completion = completion
        self.deadline = deadline
    }
}

public struct BMAPResponse: Sendable, Equatable {
    /// The terminal packet, or nil for `.noReply` and partial `.collect` results.
    public var reply: BMAPPacket?
    public var collected: [BMAPPacket]

    public init(reply: BMAPPacket?, collected: [BMAPPacket] = []) {
        self.reply = reply
        self.collected = collected
    }
}
