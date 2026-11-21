import BoseKit
import Foundation

/// Why a typed or spoken command couldn't run. The text is what Siri,
/// Spotlight and Shortcuts show.
public enum CommandError: Error, Equatable, LocalizedError {
    case notConnected
    case unavailable(String)
    case unknownMode(String, available: [String])
    case unknownDevice(String)
    case failed(UserMessage)

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            "BoseBuddy isn't connected to your headphones. Connect them to this Mac first."
        case .unavailable(let feature):
            "Your headphones don't support \(feature)."
        case .unknownMode(let phrase, let available):
            "There's no mode called “\(phrase)”. Try \(available.formatted(.list(type: .or)))."
        case .unknownDevice(let phrase):
            "No device called “\(phrase)” is paired with your headphones."
        case .failed(let message):
            message.text
        }
    }
}

public struct BatteryStatus: Equatable, Sendable {
    public let name: String
    public let percent: Int
    public let charging: Bool

    public var summary: String {
        "\(name) is at \(percent)%\(charging ? " and charging" : "")."
    }
}

/// The command surface used by App Intents (Spotlight, Siri, Shortcuts).
/// Each call resolves the user's words against the live device and throws a
/// `CommandError` instead of posting a banner.
public extension AppModel {
    var headphonesName: String {
        snapshot?[ProductInfo.self]?.name ?? coordinator.headphones?.name ?? "Your headphones"
    }

    /// Whether the connected headphones let their name be changed.
    var canRename: Bool {
        guard let snapshot = readySnapshot, snapshot[ProductInfo.self] != nil else { return false }
        return ProductInfo.canRename(snapshot.capabilities)
    }

    /// Current modes, for suggestions. Empty when not connected.
    var availableModes: [NoiseModes.Mode] { readySnapshot?[NoiseModes.self]?.modes ?? [] }

    /// Paired devices, for suggestions. Empty when not connected.
    var availablePeers: [Peer] { readySnapshot?[PairedDevices.self]?.peers ?? [] }

    @discardableResult
    func setNoiseMode(_ phrase: String) async throws(CommandError) -> NoiseModes.Mode {
        let modes = try modesOrThrow()
        guard let mode = CommandResolver.mode(for: phrase, in: modes) else {
            throw .unknownMode(phrase, available: modes.map(\.name))
        }
        return try await select(mode)
    }

    /// Turns noise cancelling on or off: with the headphones' own switch when
    /// they have one, otherwise by picking the quietest / most aware mode.
    /// Returns a one-line summary for Siri and Spotlight.
    @discardableResult
    func setNoiseCancellation(_ enabled: Bool) async throws(CommandError) -> String {
        guard let snapshot = readySnapshot else { throw .notConnected }
        if snapshot.has(NoiseCancelling.self) {
            await setNoiseCancellingEnabled(enabled)
            try throwIfFailed()
            return "Noise cancelling is \(enabled ? "on" : "off")."
        }
        if snapshot.has(ClassicNoiseCancelling.self) {
            await setClassicNoiseCancelling(enabled ? .high : .off)
            try throwIfFailed()
            return "Noise cancelling is \(enabled ? "on" : "off")."
        }
        let modes = try modesOrThrow()
        guard let mode = CommandResolver.ancMode(enabled: enabled, in: modes) else {
            throw .unavailable("switching noise cancelling \(enabled ? "on" : "off")")
        }
        let selected = try await select(mode)
        return "Noise cancelling is \(enabled ? "on" : "off") — \(selected.name)."
    }

    /// Sets cancelling strength, 0 (least) … 10 (most).
    func setNoiseCancellingStrengthCommand(_ strength: Int) async throws(CommandError) {
        guard let snapshot = readySnapshot else { throw .notConnected }
        guard snapshot.has(NoiseCancelling.self) else { throw .unavailable("adjustable noise cancelling") }
        guard (0...NoiseCancelling.maxStrength).contains(strength) else {
            throw .failed(.generic("Choose a level from 0 to \(NoiseCancelling.maxStrength)."))
        }
        await setNoiseCancellingStrength(strength)
        try throwIfFailed()
    }

    @discardableResult
    func connectDevice(named phrase: String) async throws(CommandError) -> Peer {
        let peer = try peerOrThrow(phrase)
        await connect(peer)
        try throwIfFailed()
        return peer
    }

    @discardableResult
    func disconnectDevice(named phrase: String) async throws(CommandError) -> Peer {
        let peer = try peerOrThrow(phrase)
        await disconnect(peer)
        try throwIfFailed()
        return peer
    }

    func setMultipointEnabled(_ enabled: Bool) async throws(CommandError) {
        guard let snapshot = readySnapshot else { throw .notConnected }
        guard snapshot.has(Multipoint.self) else { throw .unavailable("multipoint") }
        await setMultipoint(enabled)
        try throwIfFailed()
    }

    func setImmersiveAudioCommand(_ setting: ImmersiveAudio.Setting) async throws(CommandError) {
        guard let snapshot = readySnapshot else { throw .notConnected }
        guard snapshot.has(ImmersiveAudio.self) else { throw .unavailable("Immersive Audio") }
        await setImmersiveAudio(setting)
        try throwIfFailed()
    }

    func setShortcutCommand(_ action: ShortcutButton.Action) async throws(CommandError) {
        guard let snapshot = readySnapshot else { throw .notConnected }
        guard snapshot.has(ShortcutButton.self) else { throw .unavailable("the Shortcut button") }
        await setShortcutAction(action)
        try throwIfFailed()
    }

    func batteryStatus() throws(CommandError) -> BatteryStatus {
        guard let snapshot = readySnapshot else { throw .notConnected }
        guard let battery = snapshot[Battery.self] else { throw .unavailable("battery level") }
        return BatteryStatus(name: headphonesName, percent: battery.percent, charging: battery.charging)
    }

    // MARK: - Internals

    private var readySnapshot: DeviceSnapshot? {
        guard coordinator.session != nil, let snapshot, snapshot.phase == .ready else { return nil }
        return snapshot
    }

    private func modesOrThrow() throws(CommandError) -> [NoiseModes.Mode] {
        guard let snapshot = readySnapshot else { throw .notConnected }
        guard let modes = snapshot[NoiseModes.self]?.modes, !modes.isEmpty else { throw .unavailable("noise modes") }
        return modes
    }

    private func peerOrThrow(_ phrase: String) throws(CommandError) -> Peer {
        guard let snapshot = readySnapshot else { throw .notConnected }
        guard let peers = snapshot[PairedDevices.self]?.peers else { throw .unavailable("device switching") }
        guard let peer = CommandResolver.peer(named: phrase, in: peers) else { throw .unknownDevice(phrase) }
        return peer
    }

    private func select(_ mode: NoiseModes.Mode) async throws(CommandError) -> NoiseModes.Mode {
        await selectMode(mode.index)
        try throwIfFailed()
        return mode
    }

    private func throwIfFailed() throws(CommandError) {
        if let message { throw .failed(message) }
    }
}
