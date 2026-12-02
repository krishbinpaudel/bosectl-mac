import BMAP
import BoseKit
import BoseSystem
import BoseTransport
import Observation

/// Decides when to attach to the headphones and owns the resulting session.
///
/// Rules (spec §10.3):
/// - Attach automatically only when macOS reports the headphones connected,
///   or a matching audio output exists. Opening the control channel never
///   creates an audio connection, so attaching can't displace another device.
/// - Triggers: `start()`, a Bluetooth connect event, system wake.
/// - No retry loop. After a failure or link loss the coordinator is idle
///   until the next trigger or an explicit user request.
@MainActor @Observable
public final class ConnectionCoordinator {
    public enum State: Equatable, Sendable {
        case idle
        case attaching(BluetoothAddress)
        case attached(BluetoothAddress)
        case failed(UserMessage)
    }

    public private(set) var state: State = .idle
    public private(set) var session: DeviceSession?
    public private(set) var headphones: PairedHeadphones?
    /// Every Bose headphone paired with this Mac, from the last scan.
    public private(set) var paired: [PairedHeadphones] = []
    public private(set) var snapshot: DeviceSnapshot?
    /// Why the last attached session ended, if it ended on its own.
    public private(set) var lastLinkLoss: String?

    /// Called once per new session, before it starts loading.
    @ObservationIgnored public var onSessionStarted: (@MainActor (DeviceSession) async -> Void)?
    /// Called when the attached headphones report a new battery state.
    @ObservationIgnored public var onBatteryChanged: (@MainActor (PairedHeadphones, DeviceSnapshot) -> Void)?
    /// Called after every scan of the paired headphones.
    @ObservationIgnored public var onPairedChanged: (@MainActor ([PairedHeadphones]) -> Void)?

    @ObservationIgnored private let environment: any HeadphoneEnvironment
    /// Remembers the user's choice when several headphones are paired. nil in
    /// tests and previews that don't care, which keeps the choice in memory.
    @ObservationIgnored private let preferences: Preferences?
    @ObservationIgnored private var preferredInMemory: BluetoothAddress?
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    @ObservationIgnored private var sessionGeneration = 0
    /// While set, nothing attaches (another reader has the channel).
    @ObservationIgnored private var attachHeld = false
    @ObservationIgnored private var loggedPhase: DeviceSnapshot.Phase?

    public init(environment: any HeadphoneEnvironment, preferences: Preferences? = nil) {
        self.environment = environment
        self.preferences = preferences
    }

    /// The headphones automatic attach tries first.
    public private(set) var preferredAddress: BluetoothAddress? {
        get {
            guard let preferences else { return preferredInMemory }
            return preferences.preferredHeadphones.flatMap(BluetoothAddress.init(string:))
        }
        set {
            if let preferences { preferences.preferredHeadphones = newValue?.description }
            else { preferredInMemory = newValue }
        }
    }

    /// Whether there's evidence these headphones are connected to this Mac.
    public func isAvailable(_ headphones: PairedHeadphones) -> Bool {
        PairedHeadphonesLocator.isAvailable(headphones) { environment.audioAvailable(for: $0) }
    }

    /// Re-reads the paired list (for the headphones picker).
    public func refreshPaired() async {
        paired = await environment.pairedHeadphones()
        onPairedChanged?(paired)
    }

    /// Begins listening for triggers and makes the first automatic attempt.
    public func start() {
        guard listeners.isEmpty else { return }
        let connections = environment.connectionEvents
        let wakes = environment.wakeEvents
        listeners.append(Task { [weak self] in
            for await event in connections { await self?.handle(event) }
        })
        listeners.append(Task { [weak self] in
            for await _ in wakes { await self?.attachIfAvailable() }
        })
        Task { await attachIfAvailable() }
    }

    /// The user clicked Connect: attach, and report why if we can't.
    public func userRequestedConnect() async {
        guard !isBusy else { return }
        guard let target = await candidate() else {
            state = .failed(.headphonesNotConnected)
            return
        }
        await attach(target, userInitiated: true)
    }

    /// The user picked other paired headphones: remember the choice, close the
    /// current session and attach to them.
    public func switchHeadphones(to address: BluetoothAddress) async {
        await refreshPaired()
        guard let target = paired.first(where: { $0.address == address }) else { return }
        preferredAddress = address
        if headphones?.address == address, session != nil { return }
        await detach()
        guard isAvailable(target) else {
            headphones = target
            state = .failed(.headphonesNotConnectedNamed(target.name))
            return
        }
        await attach(target, userInitiated: true)
    }

    /// Closes the session deliberately. On return the coordinator is idle and
    /// ready to attach again; the closed session's late events are ignored.
    public func detach() async {
        guard let session else { return }
        sessionGeneration += 1
        self.session = nil
        snapshot = nil
        state = .idle
        await session.close()
    }

    /// Closes the session and keeps it closed while `body` uses the channel
    /// to the headphones (nil when none are connected), then attaches again.
    public func withChannelReleased<T>(_ body: (PairedHeadphones?) async -> T) async -> T {
        let target = session != nil ? headphones : await candidate()
        attachHeld = true
        await detach()
        let result = await body(target)
        attachHeld = false
        await attachIfAvailable()
        return result
    }

    /// The user acknowledged the link-loss notice.
    public func clearLinkLoss() { lastLinkLoss = nil }

    // MARK: - Internals

    private var isBusy: Bool {
        switch state {
        case .attaching, .attached: true
        case .idle, .failed: false
        }
    }

    private func handle(_ event: BluetoothConnectionObserver.Event) async {
        switch event {
        case .connected:
            await attachIfAvailable()
        case .disconnected(let address):
            guard address == headphones?.address else { return }
            await detach()
            // Other paired headphones may still be connected.
            await attachIfAvailable()
        }
    }

    private func attachIfAvailable() async {
        guard !isBusy, let target = await candidate() else { return }
        await attach(target, userInitiated: false)
    }

    /// Rescans the paired list and picks the headphones to attach to.
    private func candidate() async -> PairedHeadphones? {
        await refreshPaired()
        return PairedHeadphonesLocator.attachable(paired, preferred: preferredAddress) {
            environment.audioAvailable(for: $0)
        }
    }

    private func attach(_ target: PairedHeadphones, userInitiated: Bool) async {
        guard !isBusy, !attachHeld else { return }
        state = .attaching(target.address)
        headphones = target
        lastLinkLoss = nil
        let profile = ProductProfiles.profile(for: target.identity)
        let channel: any ByteChannel
        do {
            channel = try await environment.openChannel(for: target, profile: profile)
        } catch {
            Log.record("Attach to \(target.name) failed: \(error)", level: .error)
            state = userInitiated ? .failed(UserMessage.from(error, peerName: nil)) : .idle
            return
        }

        let session = DeviceSession(channel: channel, identity: target.identity, logger: Log.session)
        sessionGeneration += 1
        let generation = sessionGeneration
        self.session = session
        loggedPhase = nil
        state = .attached(target.address)
        Log.record("Attached to \(target.name) [\(target.identity.map(String.init(describing:)) ?? "no Device ID")]")

        await onSessionStarted?(session)
        let snapshots = session.snapshots
        Task { [weak self] in
            for await snapshot in snapshots { self?.apply(snapshot, generation: generation) }
            self?.sessionEnded(generation: generation)
        }
        Task { await session.run() }
    }

    private func apply(_ snapshot: DeviceSnapshot, generation: Int) {
        guard generation == sessionGeneration else { return }
        let batteryChanged = snapshot[Battery.self] != nil && snapshot[Battery.self] != self.snapshot?[Battery.self]
        self.snapshot = snapshot
        if batteryChanged, let headphones { onBatteryChanged?(headphones, snapshot) }
        if case .closed(let reason) = snapshot.phase { lastLinkLoss = reason }
        if snapshot.phase != loggedPhase {
            loggedPhase = snapshot.phase
            logPhase(snapshot)
        }
    }

    /// Session progress for the shareable log: what was found and what loaded.
    private func logPhase(_ snapshot: DeviceSnapshot) {
        switch snapshot.phase {
        case .ready:
            let capabilities = snapshot.capabilities.map {
                "\($0.source.rawValue), \($0.addresses.count) functions"
            } ?? "none"
            Log.record("Ready: profile \(snapshot.profileName); capabilities \(capabilities); features "
                       + snapshot.activeFeatures.map(\.rawValue).sorted().joined(separator: ", "))
        case .closed(let reason):
            Log.record("Session phase: closed (\(reason))")
        default:
            Log.record("Session phase: \(snapshot.phase)")
        }
    }

    private func sessionEnded(generation: Int) {
        guard generation == sessionGeneration else { return }
        if let reason = lastLinkLoss { Log.record("Session closed: \(reason)") }
        session = nil
        state = .idle
    }
}
