import BMAP
import BoseTransport
import Testing
@testable import BoseKit

/// Runs a session over `device` and collects every snapshot until `.ready`
/// (or closure), returning the session and the snapshots so far.
private func startSession(_ device: ScriptedDevice, identity: ProductIdentity? = PreviewFixtures.qcIdentity,
                          interval: Duration? = nil) async -> (DeviceSession, SnapshotRecorder) {
    let session = DeviceSession(channel: device, identity: identity, refreshIntervalOverride: interval)
    let recorder = SnapshotRecorder(session.snapshots)
    Task { await session.run() }
    await recorder.waitUntil { $0.phase == .ready || { if case .closed = $0.phase { true } else { false } }($0) }
    return (session, recorder)
}

/// Collects snapshots from a session's stream.
actor SnapshotRecorder {
    private(set) var all: [DeviceSnapshot] = []
    private var finished = false
    private var waiters: [(predicate: @Sendable (DeviceSnapshot) -> Bool, continuation: CheckedContinuation<Void, Never>)] = []

    init(_ stream: AsyncStream<DeviceSnapshot>) {
        Task { await self.consume(stream) }
    }

    var latest: DeviceSnapshot? { all.last }
    var isFinished: Bool { finished }

    func waitUntil(timeout: Duration = .seconds(3), _ predicate: @escaping @Sendable (DeviceSnapshot) -> Bool) async {
        if let latest = all.last, predicate(latest) { return }
        await withCheckedContinuation { continuation in
            waiters.append((predicate, continuation))
            Task {
                try? await Task.sleep(for: timeout)
                self.flushTimedOut()
            }
        }
    }

    private func consume(_ stream: AsyncStream<DeviceSnapshot>) async {
        for await snapshot in stream {
            all.append(snapshot)
            let ready = waiters.filter { $0.predicate(snapshot) }
            waiters.removeAll { $0.predicate(snapshot) }
            ready.forEach { $0.continuation.resume() }
        }
        finished = true
        flushTimedOut()
    }

    private func flushTimedOut() {
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.continuation.resume() }
    }
}

@Suite struct DeviceSessionTests {
    @Test func reachesReadyWithAllFixtureFeatures() async throws {
        let (session, recorder) = await startSession(PreviewFixtures.qcHeadphones())
        defer { withExtendedLifetime(session) {} }
        let snapshot = try #require(await recorder.latest)
        #expect(snapshot.phase == .ready)
        #expect(snapshot.profileName == "Bose QC Headphones")
        #expect(snapshot[Battery.self] == Battery.State(percent: 30, charging: false))
        #expect(snapshot[NoiseModes.self]?.modes.map(\.name) == ["Quiet", "Aware"])
        #expect(snapshot[Equalizer.self]?.bands.count == 3)
        #expect(snapshot[Multipoint.self]?.enabled == true)
        #expect(snapshot[Sidetone.self] == Sidetone.State(level: 0))
        #expect(snapshot[PairedDevices.self]?.peers.first?.isLocal == true)
        #expect(snapshot[AudioSource.self]?.activeAddress == PreviewFixtures.iPhone)
        #expect(snapshot[ProductInfo.self]?.firmware == "1.0.6-80+f5f219b")
        #expect(snapshot[PairingMode.self] == PairingMode.State(active: false))
        #expect(snapshot[Power.self] == Power.State())
        // 0x4075 has no evidence for 31.10, 1.9 or 1.4, so the features on them
        // aren't seeded; the QC35-family control is for products without modes.
        #expect(snapshot.activeFeatures == Set(FeatureRegistry.all.map { $0.id })
            .subtracting([ImmersiveAudio.id, NoiseCancelling.id, ShortcutButton.id, ClassicNoiseCancelling.id,
                          AutoOff.id]))
    }

    @Test func qc2ReachesReadyWithEveryFeature() async throws {
        let (session, recorder) = await startSession(PreviewFixtures.qcHeadphones(), identity: PreviewFixtures.qc2Identity)
        defer { withExtendedLifetime(session) {} }
        let snapshot = try #require(await recorder.latest)
        #expect(snapshot.profileName == "Bose QC 2 Headphones")
        // Every feature but the QC35-family control, which is for products without modes.
        #expect(snapshot.activeFeatures == Set(FeatureRegistry.all.map { $0.id }).subtracting([ClassicNoiseCancelling.id]))
        #expect(snapshot[ImmersiveAudio.self] == ImmersiveAudio.State(setting: .off))
        #expect(snapshot[AutoOff.self]?.minutes == 0)
    }

    @Test func batteryAndModesPublishBeforePeers() async throws {
        let (session, recorder) = await startSession(PreviewFixtures.qcHeadphones())
        defer { withExtendedLifetime(session) {} }
        let all = await recorder.all
        let firstBattery = try #require(all.firstIndex { $0[Battery.self] != nil })
        let firstModes = try #require(all.firstIndex { $0[NoiseModes.self] != nil })
        let firstPeers = try #require(all.firstIndex { $0[PairedDevices.self] != nil })
        #expect(firstBattery < firstPeers)
        #expect(firstModes < firstPeers)
        #expect(all.first?.phase == .connecting)
    }

    @Test func featureLoadErrorDropsOnlyThatFeature() async throws {
        let device = PreviewFixtures.qcHeadphones(overrides: [
            .init(1, 11): { _ in [BMAPPacket(address: .init(1, 11), op: .error, payload: [4])] },
        ])
        let (session, recorder) = await startSession(device)
        defer { withExtendedLifetime(session) {} }
        let snapshot = try #require(await recorder.latest)
        #expect(snapshot.phase == .ready)
        #expect(snapshot[Sidetone.self] == nil)
        #expect(!snapshot.activeFeatures.contains(Sidetone.id))
        #expect(snapshot[Battery.self] != nil)
    }

    @Test func transientLoadErrorKeepsFeatureForRetry() async throws {
        let device = PreviewFixtures.qcHeadphones(overrides: [
            .init(1, 11): { _ in [BMAPPacket(address: .init(1, 11), op: .error, payload: [12])] },
        ])
        let (session, recorder) = await startSession(device)
        #expect(await recorder.latest?.activeFeatures.contains(Sidetone.id) == true)
        await device.reply(to: .init(1, 11)) { _ in [.status(.init(1, 11), [1, 2])] }
        await session.refresh([Sidetone.id])
        await recorder.waitUntil { $0[Sidetone.self] != nil }
        #expect(await recorder.latest?[Sidetone.self] == Sidetone.State(level: 2))
    }

    @Test func notificationUpdatesBattery() async throws {
        let device = PreviewFixtures.qcHeadphones()
        let (session, recorder) = await startSession(device)
        defer { withExtendedLifetime(session) {} }
        await device.emit(.status(.init(2, 2), [12]))
        await recorder.waitUntil { $0[Battery.self]?.percent == 12 }
        #expect(await recorder.latest?[Battery.self]?.percent == 12)
    }

    @Test func peerNotificationTriggersReload() async throws {
        let model = PreviewFixtures.QCModel()
        let device = PreviewFixtures.qcHeadphones(model: model)
        let (session, recorder) = await startSession(device)
        defer { withExtendedLifetime(session) {} }
        model.update { $0.peers[PreviewFixtures.iPad]?.connected = true }
        await device.emit(.status(.init(4, 4), [0]))
        await recorder.waitUntil { snapshot in
            snapshot[PairedDevices.self]?.peers.first { $0.address == PreviewFixtures.iPad }?.connected == true
        }
        let iPad = await recorder.latest?[PairedDevices.self]?.peers.first { $0.address == PreviewFixtures.iPad }
        #expect(iPad?.connected == true)
    }

    @Test func linkLossClosesSession() async throws {
        let device = PreviewFixtures.qcHeadphones()
        let (session, recorder) = await startSession(device)
        defer { withExtendedLifetime(session) {} }
        let started = ContinuousClock.now
        await device.closeRemotely("out of range")
        await recorder.waitUntil { $0.phase == .closed(reason: "out of range") }
        #expect(await recorder.latest?.phase == .closed(reason: "out of range"))
        #expect(ContinuousClock.now - started < .milliseconds(200))
        try await Task.sleep(for: .milliseconds(20))
        #expect(await recorder.isFinished)
    }

    @Test func performUpdatesState() async throws {
        let (session, recorder) = await startSession(PreviewFixtures.qcHeadphones())
        try await session.perform(NoiseModes.self) { feature, context, state throws(TransportError) in
            try await feature.select(1, in: state, context: context)
        }
        await recorder.waitUntil { $0[NoiseModes.self]?.current == 1 }
        #expect(await recorder.latest?[NoiseModes.self]?.current == 1)
    }

    @Test func performUnsupportedThrows() async throws {
        let device = PreviewFixtures.qcHeadphones(overrides: [
            .init(7, 4): { _ in [BMAPPacket(address: .init(7, 4), op: .error, payload: [4])] },
        ])
        // Unknown product whose sweep finds no 7.4 ⇒ Power inactive.
        let (session, _) = await startSession(device, identity: nil)
        await #expect(throws: SessionError.featureUnavailable(Power.id)) {
            try await session.perform(Power.self) { feature, context, state throws(TransportError) in
                try await feature.powerOff(context: context)
                return state
            }
        }
    }

    @Test func periodicRefreshOnlyWhileWatching() async throws {
        let device = PreviewFixtures.qcHeadphones()
        let (session, _) = await startSession(device, interval: .milliseconds(50))
        let baseline = await device.writes.filter { $0.address == .init(2, 2) }.count
        try await Task.sleep(for: .milliseconds(150))
        #expect(await device.writes.filter { $0.address == .init(2, 2) }.count == baseline)
        await session.setWatching(true)
        try await Task.sleep(for: .milliseconds(180))
        #expect(await device.writes.filter { $0.address == .init(2, 2) }.count >= baseline + 2)
    }

    @Test func menuBarBatteryRefreshesWithoutWatching() async throws {
        let device = PreviewFixtures.qcHeadphones()
        let (session, _) = await startSession(device, interval: .milliseconds(50))
        let baseline = await device.writes.filter { $0.address == .init(2, 2) }.count
        await session.setMenuBarBatteryVisible(true)
        try await Task.sleep(for: .milliseconds(180))
        #expect(await device.writes.filter { $0.address == .init(2, 2) }.count >= baseline + 2)
        #expect(await device.writes.filter { $0.address == .init(4, 4) }.count == 1)
    }

    @Test func refreshKeepsModeListAndRereadsCurrentMode() async throws {
        let model = PreviewFixtures.QCModel()
        let device = PreviewFixtures.qcHeadphones(model: model)
        let (session, recorder) = await startSession(device)
        let lists = await device.writes.filter { $0.address == .init(31, 1) }.count
        model.update { $0.currentMode = 1 }
        await session.refresh()
        await recorder.waitUntil { $0[NoiseModes.self]?.current == 1 }
        #expect(await recorder.latest?[NoiseModes.self]?.current == 1)
        #expect(await recorder.latest?[NoiseModes.self]?.modes.count == 2)
        #expect(await device.writes.filter { $0.address == .init(31, 1) }.count == lists)
    }

    @Test func unknownProductFindsCommandOnlyFeaturesBySweep() async throws {
        // Power and PairingMode have no readable state; their command
        // addresses must still be probed so unknown products get them.
        let device = PreviewFixtures.qcHeadphones(overrides: [
            .init(7, 4): { packet in packet.op == .get ? [.status(.init(7, 4), [1])] : [] },
            .init(31, 1): { packet in
                packet.op == .get ? [BMAPPacket(address: .init(31, 1), op: .error, payload: [5])]
                                  : [modeRecord(index: 0, name: "Quiet", cnc: 0),
                                     BMAPPacket(address: .init(31, 1), op: .result)]
            },
        ])
        let (session, recorder) = await startSession(device, identity: nil)
        defer { withExtendedLifetime(session) {} }
        let snapshot = try #require(await recorder.latest)
        #expect(snapshot.capabilities?.source == .sweep)
        #expect(snapshot.has(Power.self))
        #expect(snapshot.has(PairingMode.self))
        #expect(snapshot[NoiseModes.self]?.modes.map(\.name) == ["Quiet"])
        #expect(snapshot.capabilities?.supports(.init(4, 1)) == true)
    }

    @Test func changesMadeOnTheHeadphonesAppearWhileWatching() async throws {
        // The headphones don't announce button presses (e.g. the Shortcut
        // button cycling Immersive Audio), so live settings are re-read while
        // the panel is open.
        let model = PreviewFixtures.QCModel()
        let device = PreviewFixtures.qcHeadphones(model: model)
        let (session, recorder) = await startSession(device, identity: PreviewFixtures.qc2Identity,
                                                     interval: .milliseconds(50))
        defer { withExtendedLifetime(session) {} }
        await session.setWatching(true)
        model.update { $0.liveSettings[2] = 2; $0.currentMode = 0xFF }   // pressed the Shortcut button
        await recorder.waitUntil { $0[ImmersiveAudio.self]?.setting == .motion && $0[NoiseModes.self]?.current == nil }
        #expect(await recorder.latest?[ImmersiveAudio.self]?.setting == .motion)
        #expect(await recorder.latest?[NoiseModes.self]?.current == nil)
    }

    @Test func liveSettingsPollQuicklyOnlyWhileWatching() throws {
        let caps = CapabilitySet(addresses: [.init(31, 10), .init(31, 3)], source: .seed)
        let profile = ProductProfiles.qc2Headphones
        #expect(try #require(ImmersiveAudio.make(capabilities: caps, profile: profile)).refreshPolicy == .periodic(.seconds(2)))
        #expect(try #require(NoiseCancelling.make(capabilities: caps, profile: profile)).refreshPolicy == .periodic(.seconds(2)))
        #expect(try #require(NoiseModes.make(capabilities: caps, profile: profile)).refreshPolicy == .periodic(.seconds(2)))
        #expect(!RefreshScheduler.shouldRun(ImmersiveAudio.id, watching: false, menuBarBattery: true))
    }

    let policies: [(FeatureID, RefreshPolicy)] = [
        (Battery.id, .periodic(.seconds(15))),
        (PairedDevices.id, .periodic(.seconds(60))),
        (NoiseModes.id, .liveWhileWatching),
        (NoiseCancelling.id, .liveWhileWatching),
        (ImmersiveAudio.id, .liveWhileWatching),
        (Equalizer.id, .onDemand),
    ]

    @Test func planIsEmptyWhenNobodyIsLooking() {
        #expect(RefreshScheduler.plan(policies, watching: false, menuBarBattery: false).isEmpty)
    }

    @Test func planReadsOnlyBatteryRarelyForTheMenuBar() {
        let plan = RefreshScheduler.plan(policies, watching: false, menuBarBattery: true)
        #expect(plan == [RefreshScheduler.backgroundBatteryInterval: [Battery.id]])
        #expect(RefreshScheduler.backgroundBatteryInterval == .seconds(300))
    }

    @Test func planGroupsByIntervalWhileWatching() {
        let plan = RefreshScheduler.plan(policies, watching: true, menuBarBattery: true)
        #expect(plan == [
            .seconds(2): [NoiseModes.id, NoiseCancelling.id, ImmersiveAudio.id],
            .seconds(15): [Battery.id],
            .seconds(60): [PairedDevices.id],
        ])
    }

    @Test func sessionRunsTimersOnlyWhenNeeded() async throws {
        let (session, _) = await startSession(PreviewFixtures.qcHeadphones(), identity: PreviewFixtures.qc2Identity)
        defer { withExtendedLifetime(session) {} }
        #expect(await session.refreshTimerIntervals.isEmpty)
        await session.setMenuBarBatteryVisible(true)
        #expect(await session.refreshTimerIntervals == [.seconds(300)])
        await session.setWatching(true)
        #expect(await session.refreshTimerIntervals == [.seconds(2), .seconds(15), .seconds(60)])
        await session.setWatching(false)
        await session.setMenuBarBatteryVisible(false)
        #expect(await session.refreshTimerIntervals.isEmpty)
    }

    @Test func refreshPolicyRules() {
        #expect(RefreshScheduler.shouldRun(Battery.id, watching: false, menuBarBattery: true))
        #expect(!RefreshScheduler.shouldRun(PairedDevices.id, watching: false, menuBarBattery: true))
        #expect(RefreshScheduler.shouldRun(PairedDevices.id, watching: true, menuBarBattery: false))
    }
}
