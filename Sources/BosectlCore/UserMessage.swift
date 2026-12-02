import BMAP
import BoseKit
import BoseTransport

/// Every user-facing error message, mapped from errors in one place.
/// Copy is carried over from BoseBuddy 1.x.
public enum UserMessage: Equatable, Sendable {
    case headphonesNotConnected
    /// One of several paired headphones was chosen but isn't connected to this Mac.
    case headphonesNotConnectedNamed(String)
    case channelOpenFailed
    case linkLost
    case macAudioDidNotAppear
    case macAudioDidNotDisconnect
    case peerUnavailable(String)
    case peerNoAnswer(String)
    case peerNotPaired(String)
    case multipointOff(String)
    case couldNotConnect(String, reason: String)
    case headphonesBusy
    case couldNotDisconnect(String)
    case noResponse
    case featureUnavailable
    case loginItemFailed(String)
    case hammerspoonSetupFailed(String)
    /// A diagnostic report was saved to the Desktop (file name).
    case reportSaved(String)
    case reportFailed(String)
    case upToDate(String)
    case updateFailed(String)
    case generic(String)

    /// Good news rather than a problem.
    public var isInfo: Bool {
        switch self {
        case .reportSaved, .upToDate: true
        default: false
        }
    }

    public var text: String {
        switch self {
        case .headphonesNotConnected:
            "Connect the headphones from the side button or the Bose app on your phone, then try again."
        case .headphonesNotConnectedNamed(let name):
            "\(name) isn't connected to this Mac. Turn them on, or connect them from Bluetooth settings, then try again."
        case .channelOpenFailed:
            "Connected to the headphones but couldn't open the Bluetooth channel."
        case .linkLost:
            "Bluetooth connection lost. Mac audio may be unaffected; tap Connect to reconnect."
        case .macAudioDidNotAppear:
            "macOS still isn't offering the headphones as an output. Press the Bluetooth button on the headphones, then try again."
        case .macAudioDidNotDisconnect:
            "Couldn't disconnect this Mac's audio. Try the Bluetooth button on the headphones."
        case .peerUnavailable(let name):
            "\(name) isn't available. Make sure it's nearby and Bluetooth is on."
        case .peerNoAnswer(let name):
            "\(name) didn't answer. Make sure it's awake, nearby, and Bluetooth is on."
        case .peerNotPaired(let name):
            "\(name) is no longer paired with the headphones."
        case .multipointOff(let name):
            "Turn on Multipoint to connect \(name) alongside another device."
        case .couldNotConnect(let name, let reason):
            "Couldn't connect \(name) (\(reason))."
        case .headphonesBusy:
            "The headphones are busy. Try again in a moment."
        case .couldNotDisconnect(let name):
            "Couldn't disconnect \(name). Try again."
        case .noResponse:
            "The headphones didn't respond in time."
        case .featureUnavailable:
            "These headphones don't support that."
        case .loginItemFailed(let detail):
            "Couldn't update the login item: \(detail)"
        case .hammerspoonSetupFailed(let detail):
            "Couldn't set up Hammerspoon: \(detail)"
        case .reportSaved(let name):
            "Saved \(name) to your Desktop. Send that file to whoever asked for it."
        case .upToDate(let version):
            "bosectl \(version) is the latest version."
        case .updateFailed(let detail):
            "Couldn't update: \(detail)"
        case .reportFailed(let detail):
            "Couldn't save the diagnostic report: \(detail)"
        case .generic(let text):
            text
        }
    }

    /// Maps any error from the session or transport. `peerName` names the
    /// device a peer command targeted, for messages that mention it.
    public static func from(_ error: any Error, peerName: String?) -> UserMessage {
        if let error = error as? SessionError {
            switch error {
            case .featureUnavailable: return .featureUnavailable
            }
        }
        guard let error = error as? TransportError else { return .generic(String(describing: error)) }
        switch error {
        case .device(let code, _):
            switch (code, peerName) {
            case (.deviceBusy, _): return .headphonesBusy
            case (.dataUnavailable, let name?): return .peerUnavailable(name)
            case (.temporaryFailure, let name?): return .peerNoAnswer(name)
            case (.deviceNotFound, let name?): return .peerNotPaired(name)
            // Not in the published code table; a 0x4083 returns it for CONNECT
            // only while multipoint is off.
            case (.other(13), let name?): return .multipointOff(name)
            case (_, let name?): return .couldNotConnect(name, reason: describe(code))
            case (_, nil): return .generic("The headphones returned \(describe(code)).")
            }
        case .linkClosed, .notOpen: return .linkLost
        case .timeout: return .noResponse
        case .openFailed(.notConnected), .openFailed(.notPaired): return .headphonesNotConnected
        case .openFailed(.noControlChannel): return .channelOpenFailed
        case .unsupported: return .featureUnavailable
        case .writeFailed(let status): return .generic("Bluetooth write failed (status \(status)).")
        case .malformed: return .generic("The headphones sent data bosectl couldn't read.")
        }
    }

    static func describe(_ code: DeviceErrorCode) -> String {
        switch code {
        case .unknown: "unknown error"
        case .badLength: "bad length"
        case .checksum: "checksum error"
        case .unsupportedBlock: "unsupported block"
        case .unsupportedFunction: "unsupported function"
        case .operatorNotSupported: "operator not supported"
        case .invalidData: "invalid data"
        case .dataUnavailable: "data unavailable"
        case .temporaryFailure: "temporary failure"
        case .timeout: "timeout"
        case .invalidState: "invalid state"
        case .deviceNotFound: "device not found"
        case .deviceBusy: "device busy"
        case .invalidTransition: "invalid transition"
        case .insecureTransport: "insecure transport"
        case .other(let raw): "error \(raw)"
        }
    }
}
