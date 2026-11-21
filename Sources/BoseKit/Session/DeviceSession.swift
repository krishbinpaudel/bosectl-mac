import BMAP
import BoseTransport
import os

public enum SessionError: Error, Equatable, Sendable {
    /// The connected device doesn't have this feature.
    case featureUnavailable(FeatureID)
}

/// Owns one connected device: discovery, feature lifecycle, notification
/// routing and periodic refresh. Publishes a `DeviceSnapshot` on each change.
///
/// Lifecycle: connecting → discovering → ready → closed(reason). `closed` is
/// terminal; reconnecting means a new session.
public actor DeviceSession {
    /// Single consumer. Finishes when the session closes.
    public nonisolated let snapshots: AsyncStream<DeviceSnapshot>

    private let correlator: RequestCorrelator
    private let hub = NotificationHub()
    private let profile: ProductProfile
    private let logger: Logger
    private let intervalOverride: Duration?
    private let sink: AsyncStream<DeviceSnapshot>.Continuation

    private var snapshot: DeviceSnapshot
    private var context: FeatureContext?
    private var features: [FeatureID: AnyFeature] = [:]
    private var reloading: Set<FeatureID> = []
    private var watching = false
    private var menuBarBattery = false
    private var tasks: [Task<Void, Never>] = []
    /// One timer per interval in the current refresh plan; empty when idle.
    private var refreshTimers: [Duration: (members: [FeatureID], task: Task<Void, Never>)] = [:]

    public init(channel: any ByteChannel, identity: ProductIdentity?,
                logger: Logger = Logger(.disabled), refreshIntervalOverride: Duration? = nil) {
        self.correlator = RequestCorrelator(channel: channel, logger: logger)
        self.profile = ProductProfiles.profile(for: identity)
        self.logger = logger
        self.intervalOverride = refreshIntervalOverride
        (snapshots, sink) = AsyncStream.makeStream()
        snapshot = DeviceSnapshot(phase: .connecting, identity: identity, profileName: profile.displayName)
    }

    public var current: DeviceSnapshot { snapshot }

    /// Connects, discovers and loads. Returns when the session is ready or closed.
    public func run() async {
        guard snapshot.phase == .connecting else { return }
        publish()
        await correlator.start()
        watchLink()

        snapshot.phase = .discovering
        publish()
        let sweep = FeatureRegistry.all.reduce(into: Set<FunctionAddress>()) { $0.formUnion($1.addresses) }
        let capabilities = await CapabilityResolver.resolve(correlator: correlator, profile: profile,
                                                            knownProduct: profile.identity != nil,
                                                            sweepAddresses: sweep)
        guard !isClosed else { return }
        logger.info("capabilities (\(capabilities.source.rawValue, privacy: .public)): \(capabilities.addresses.count) functions")
        let context = FeatureContext(correlator: correlator, capabilities: capabilities, hub: hub)
        self.context = context
        snapshot.capabilities = capabilities

        for type in FeatureRegistry.all {
            if let feature = AnyFeature(type, capabilities: capabilities, profile: profile) {
                features[feature.id] = feature
            }
        }
        snapshot.activeFeatures = Set(features.keys)
        publish()

        for feature in features.values.sorted(by: { $0.loadPriority < $1.loadPriority }) {
            guard !isClosed else { return }
            await load(feature.id)
        }
        guard !isClosed else { return }
        snapshot.phase = .ready
        publish()
        reconcileRefreshTimers()
    }

    /// Reloads the given features (default: every on-demand and periodic one).
    public func refresh(_ ids: Set<FeatureID>? = nil) async {
        guard snapshot.phase == .ready else { return }
        let targets = ids ?? Set(features.values.filter { $0.refreshPolicy != .notified }.map(\.id))
        for id in targets.sorted(by: { (features[$0]?.loadPriority ?? 0) < (features[$1]?.loadPriority ?? 0) }) {
            await load(id, refreshing: true)
        }
    }

    public func setWatching(_ watching: Bool) {
        self.watching = watching
        reconcileRefreshTimers()
    }

    public func setMenuBarBatteryVisible(_ visible: Bool) {
        menuBarBattery = visible
        reconcileRefreshTimers()
    }

    /// Intervals of the timers currently running (for tests and diagnostics).
    var refreshTimerIntervals: [Duration] { refreshTimers.keys.sorted() }

    /// Runs a command on feature `F` with its current state and stores the
    /// state it returns.
    public func perform<F: Feature>(
        _ type: F.Type,
        _ operation: @Sendable (F, FeatureContext, F.State) async throws(TransportError) -> F.State
    ) async throws {
        guard let context, let erased = features[F.id], let feature = erased.base as? F else {
            throw SessionError.featureUnavailable(F.id)
        }
        let state: F.State
        if let known = snapshot[F.self] {
            state = known
        } else {
            state = try await feature.load(context)
        }
        let next = try await operation(feature, context, state)
        guard !isClosed else { return }
        snapshot.states[F.id] = AnyFeatureState(next)
        publish()
    }

    /// Closes the link. The session publishes `.closed` and finishes.
    public func close() async {
        await correlator.shutdown()
    }

    // MARK: - Internals

    private var isClosed: Bool {
        if case .closed = snapshot.phase { return true }
        return false
    }

    private func publish() { sink.yield(snapshot) }

    /// Loads a feature's state; with `refreshing`, a feature that already has
    /// state may do a cheaper partial re-read.
    private func load(_ id: FeatureID, refreshing: Bool = false) async {
        guard let feature = features[id], let context, !reloading.contains(id) else { return }
        reloading.insert(id)
        defer { reloading.remove(id) }
        do {
            let state: AnyFeatureState
            if refreshing, let current = snapshot.states[id] {
                state = try await feature.refresh(current, context)
            } else {
                state = try await feature.load(context)
            }
            guard !isClosed else { return }
            snapshot.states[id] = state
            publish()
        } catch where error.meansUnsupported {
            logger.notice("\(id, privacy: .public) unsupported, removing: \(String(describing: error), privacy: .public)")
            features[id] = nil
            snapshot.activeFeatures.remove(id)
            snapshot.states[id] = nil
            publish()
            reconcileRefreshTimers()
        } catch {
            logger.error("\(id, privacy: .public) load failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func watchLink() {
        let notifications = correlator.notifications
        let closed = correlator.closed
        tasks.append(Task { [weak self] in
            for await packet in notifications {
                await self?.route(packet)
            }
        })
        tasks.append(Task { [weak self] in
            for await reason in closed {
                await self?.didClose(reason)
            }
        })
    }

    private func route(_ packet: BMAPPacket) async {
        await hub.publish(packet)
        guard snapshot.phase == .ready else { return }
        for feature in features.values where feature.notificationAddresses.contains(packet.address) {
            if let state = snapshot.states[feature.id], let next = feature.reduce(state, packet) {
                if next != state {
                    snapshot.states[feature.id] = next
                    publish()
                }
            } else {
                await load(feature.id)
            }
        }
    }

    /// Starts, stops or rebuilds timers so they match the current plan.
    /// Nothing runs (and nothing wakes) while nobody is looking.
    private func reconcileRefreshTimers() {
        guard snapshot.phase == .ready else { return }
        let ordered = features.values.sorted { $0.loadPriority < $1.loadPriority }
        let plan = RefreshScheduler.plan(ordered.map { ($0.id, $0.refreshPolicy) },
                                         watching: watching, menuBarBattery: menuBarBattery)
        for (interval, timer) in refreshTimers where plan[interval] != timer.members {
            timer.task.cancel()
            refreshTimers[interval] = nil
        }
        for (interval, members) in plan where refreshTimers[interval] == nil {
            let period = intervalOverride ?? interval
            let task = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: period)
                    guard let self, !Task.isCancelled else { return }
                    await self.refreshTick(members)
                }
            }
            refreshTimers[interval] = (members, task)
        }
    }

    private func refreshTick(_ members: [FeatureID]) async {
        // A partial re-read: NoiseModes, for one, re-reads only the active mode.
        for id in members { await load(id, refreshing: true) }
    }

    private func didClose(_ reason: String) async {
        guard !isClosed else { return }
        snapshot.phase = .closed(reason: reason)
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        refreshTimers.values.forEach { $0.task.cancel() }
        refreshTimers.removeAll()
        await hub.finish(reason: reason)
        publish()
        sink.finish()
    }
}

/// A feature with its type erased, so the session can hold a heterogeneous set.
struct AnyFeature: Sendable {
    let id: FeatureID
    let base: any Feature
    let refreshPolicy: RefreshPolicy
    let loadPriority: Int
    let notificationAddresses: Set<FunctionAddress>
    let load: @Sendable (FeatureContext) async throws(TransportError) -> AnyFeatureState
    let refresh: @Sendable (AnyFeatureState, FeatureContext) async throws(TransportError) -> AnyFeatureState
    let reduce: @Sendable (AnyFeatureState, BMAPPacket) -> AnyFeatureState?

    init?(_ type: any Feature.Type, capabilities: CapabilitySet, profile: ProductProfile) {
        guard let erased = Self.erase(type, capabilities: capabilities, profile: profile) else { return nil }
        self = erased
    }

    private init<F: Feature>(_ feature: F) {
        id = F.id
        base = feature
        refreshPolicy = feature.refreshPolicy
        loadPriority = feature.loadPriority
        notificationAddresses = feature.notificationAddresses
        load = { context throws(TransportError) in AnyFeatureState(try await feature.load(context)) }
        refresh = { state, context throws(TransportError) in
            guard let typed = state.value as? F.State else { return AnyFeatureState(try await feature.load(context)) }
            return AnyFeatureState(try await feature.refresh(typed, context: context))
        }
        reduce = { state, packet in
            guard let typed = state.value as? F.State else { return nil }
            return feature.reduce(typed, notification: packet).map(AnyFeatureState.init)
        }
    }

    private static func erase<F: Feature>(_ type: F.Type, capabilities: CapabilitySet,
                                          profile: ProductProfile) -> AnyFeature? {
        F.make(capabilities: capabilities, profile: profile).map(AnyFeature.init)
    }
}
