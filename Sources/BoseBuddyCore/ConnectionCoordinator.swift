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
    public private(set) var snapshot: DeviceSnapshot?
    /// Why the last attached session ended, if it ended on its own.
    public private(set) var lastLinkLoss: String?

    /// Called once per new session, before it starts loading.
    @ObservationIgnored public var onSessionStarted: (@MainActor (DeviceSession) async -> Void)?

    @ObservationIgnored private let environment: any HeadphoneEnvironment
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    @ObservationIgnored private var sessionGeneration = 0

    public init(environment: any HeadphoneEnvironment) {
        self.environment = environment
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
        let paired = await environment.pairedHeadphones()
        guard let target = PairedHeadphonesLocator.attachable(paired, hasAudioRoute: {
            environment.audioAvailable(for: $0)
        }) else {
            state = .failed(.headphonesNotConnected)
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
            if address == headphones?.address { await detach() }
        }
    }

    private func attachIfAvailable() async {
        guard !isBusy else { return }
        let paired = await environment.pairedHeadphones()
        guard let target = PairedHeadphonesLocator.attachable(paired, hasAudioRoute: {
            environment.audioAvailable(for: $0)
        }) else { return }
        await attach(target, userInitiated: false)
    }

    private func attach(_ target: PairedHeadphones, userInitiated: Bool) async {
        guard !isBusy else { return }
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
        self.snapshot = snapshot
        if case .closed(let reason) = snapshot.phase { lastLinkLoss = reason }
    }

    private func sessionEnded(generation: Int) {
        guard generation == sessionGeneration else { return }
        if let reason = lastLinkLoss { Log.record("Session closed: \(reason)") }
        session = nil
        state = .idle
    }
}
