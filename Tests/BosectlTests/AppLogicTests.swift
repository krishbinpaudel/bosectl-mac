import BMAP
import BoseKit
import BoseSystem
import BoseTransport
import Foundation
import Synchronization
import Testing
@testable import BosectlCore

@MainActor
private func makeApp(_ env: FakeEnvironment, confirmBeforeSwitch: Bool = false) -> (AppModel, ConnectionCoordinator) {
    let suite = "BosectlTests.\(UUID().uuidString)"
    let preferences = Preferences(defaults: UserDefaults(suiteName: suite)!)
    preferences.confirmBeforeSwitch = confirmBeforeSwitch
    let coordinator = ConnectionCoordinator(environment: env)
    let model = AppModel(preferences: preferences, coordinator: coordinator, environment: env)
    return (model, coordinator)
}

@MainActor
private func ready(_ coordinator: ConnectionCoordinator) async -> Bool {
    await eventually { coordinator.snapshot?.phase == .ready }
}

@Suite @MainActor struct ConnectionCoordinatorTests {
    @Test func autoAttachesOnlyWhenConnected() async throws {
        let env = FakeEnvironment(connected: false, audio: false)
        let coordinator = ConnectionCoordinator(environment: env)
        coordinator.start()
        try await Task.sleep(for: .milliseconds(100))
        #expect(coordinator.state == .idle)
        #expect(env.openCount == 0)
    }

    @Test func reportsEachPairedScan() async {
        let env = FakeEnvironment()
        let coordinator = ConnectionCoordinator(environment: env)
        var reported: [[PairedHeadphones]] = []
        coordinator.onPairedChanged = { reported.append($0) }
        await coordinator.refreshPaired()
        #expect(reported == [coordinator.paired])
        #expect(reported.first?.isEmpty == false)
    }

    @Test func autoAttachesWhenAudioRouteExists() async {
        let env = FakeEnvironment(connected: false, audio: true)
        let coordinator = ConnectionCoordinator(environment: env)
        coordinator.start()
        #expect(await ready(coordinator))
    }

    @Test func attachesOnConnectEvent() async {
        let env = FakeEnvironment(connected: false)
        let coordinator = ConnectionCoordinator(environment: env)
        coordinator.start()
        env.setConnected(true)
        env.emit(.connected(FakeEnvironment.headphonesAddress))
        #expect(await eventually { coordinator.state == .attached(FakeEnvironment.headphonesAddress) })
        #expect(await ready(coordinator))
    }

    @Test func noRetryAfterLinkLoss() async throws {
        let env = FakeEnvironment()
        let coordinator = ConnectionCoordinator(environment: env)
        coordinator.start()
        #expect(await ready(coordinator))
        await env.lastDevice?.closeRemotely("out of range")
        #expect(await eventually { coordinator.state == .idle })
        #expect(coordinator.lastLinkLoss == "out of range")
        try await Task.sleep(for: .milliseconds(500))
        #expect(env.openCount == 1)
    }

    @Test func reattachesOnWake() async {
        let env = FakeEnvironment()
        let coordinator = ConnectionCoordinator(environment: env)
        coordinator.start()
        #expect(await ready(coordinator))
        await env.lastDevice?.closeRemotely("sleep")
        #expect(await eventually { coordinator.state == .idle })
        env.wake()
        #expect(await eventually { env.openCount == 2 })
        #expect(await ready(coordinator))
    }

    @Test func manualConnectWithoutDevice() async {
        let env = FakeEnvironment(paired: false)
        let coordinator = ConnectionCoordinator(environment: env)
        await coordinator.userRequestedConnect()
        #expect(coordinator.state == .failed(.headphonesNotConnected))
    }

    @Test func manualConnectOpenFailureIsReported() async {
        let env = FakeEnvironment()
        env.failOpens(with: .openFailed(.noControlChannel))
        let coordinator = ConnectionCoordinator(environment: env)
        await coordinator.userRequestedConnect()
        #expect(coordinator.state == .failed(.channelOpenFailed))
    }

    @Test func automaticOpenFailureStaysIdle() async throws {
        let env = FakeEnvironment()
        env.failOpens(with: .openFailed(.noControlChannel))
        let coordinator = ConnectionCoordinator(environment: env)
        coordinator.start()
        #expect(await eventually { env.openCount == 1 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(coordinator.state == .idle)
    }
}

@Suite @MainActor struct MultipleHeadphonesTests {
    let second = BluetoothAddress(string: "AC:BF:71:00:00:02")!

    private func preferences() -> Preferences {
        Preferences(defaults: UserDefaults(suiteName: "BosectlTests.\(UUID().uuidString)")!)
    }

    @Test func listsEveryPairedHeadphones() async {
        let env = FakeEnvironment()
        env.addHeadphones(second, name: "Bose Earbuds", connected: false)
        let coordinator = ConnectionCoordinator(environment: env, preferences: preferences())
        coordinator.start()
        #expect(await eventually { coordinator.paired.count == 2 })
    }

    @Test func switchingAttachesTheChosenHeadphonesAndRemembersThem() async {
        let env = FakeEnvironment()
        env.addHeadphones(second, name: "Bose Earbuds", connected: true)
        let prefs = preferences()
        let coordinator = ConnectionCoordinator(environment: env, preferences: prefs)
        coordinator.start()
        #expect(await eventually { coordinator.state == .attached(FakeEnvironment.headphonesAddress) })
        await coordinator.switchHeadphones(to: second)
        #expect(coordinator.state == .attached(second))
        #expect(coordinator.headphones?.address == second)
        #expect(prefs.preferredHeadphones == second.description)
    }

    @Test func automaticAttachPrefersRememberedHeadphones() async {
        let env = FakeEnvironment()
        env.addHeadphones(second, name: "Bose Earbuds", connected: true)
        let prefs = preferences()
        prefs.preferredHeadphones = second.description
        let coordinator = ConnectionCoordinator(environment: env, preferences: prefs)
        coordinator.start()
        #expect(await eventually { coordinator.state == .attached(second) })
        #expect(env.openedAddresses == [second])
    }

    @Test func switchingToDisconnectedHeadphonesExplainsWhy() async {
        let env = FakeEnvironment()
        env.addHeadphones(second, name: "Bose Earbuds", connected: false)
        let coordinator = ConnectionCoordinator(environment: env, preferences: preferences())
        coordinator.start()
        #expect(await eventually { coordinator.state == .attached(FakeEnvironment.headphonesAddress) })
        await coordinator.switchHeadphones(to: second)
        #expect(coordinator.state == .failed(.headphonesNotConnectedNamed("Bose Earbuds")))
        #expect(env.openedAddresses == [FakeEnvironment.headphonesAddress])
    }

    @Test func losingOneHeadphonesAttachesAnotherConnectedOne() async {
        let env = FakeEnvironment()
        env.addHeadphones(second, name: "Bose Earbuds", connected: true)
        let coordinator = ConnectionCoordinator(environment: env, preferences: preferences())
        coordinator.start()
        #expect(await eventually { coordinator.state == .attached(FakeEnvironment.headphonesAddress) })
        env.state.withLock { $0.paired[0].connected = false }
        env.emit(.disconnected(FakeEnvironment.headphonesAddress))
        #expect(await eventually { coordinator.state == .attached(second) })
    }
}

@Suite @MainActor struct AppModelTests {
    @Test func neverConnectsMacAudioAutomatically() async throws {
        let env = FakeEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        model.popoverOpened()
        try await Task.sleep(for: .milliseconds(100))
        let writes = await env.lastDevice?.writes ?? []
        let localConnects = writes.filter {
            $0.address == FunctionAddress(4, 1) && Array($0.payload.dropFirst()) == PreviewFixtures.thisMac.bytes
        }
        #expect(localConnects.isEmpty)
    }

    @Test func askUserPromptWhenFull() async throws {
        let env = FakeEnvironment(audio: true)
        let (model, coordinator) = makeApp(env, confirmBeforeSwitch: true)
        coordinator.start()
        #expect(await ready(coordinator))
        let iPad = try #require(model.snapshot?[PairedDevices.self]?.peers.first { $0.address == PreviewFixtures.iPad })
        await model.connect(iPad)
        let prompt = try #require(model.pendingSwitch)
        #expect(prompt.target.address == PreviewFixtures.iPad)
        #expect(Set(prompt.candidates.map(\.address)) == [PreviewFixtures.thisMac, PreviewFixtures.iPhone])
    }

    @Test func autoSwitchDropsTheOtherDevice() async throws {
        let env = FakeEnvironment(audio: true)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let iPad = try #require(model.snapshot?[PairedDevices.self]?.peers.first { $0.address == PreviewFixtures.iPad })
        await model.connect(iPad)
        #expect(await eventually {
            model.snapshot?[PairedDevices.self]?.peers.first { $0.address == PreviewFixtures.iPad }?.connected == true
        })
        let peers = model.snapshot?[PairedDevices.self]?.peers ?? []
        #expect(peers.first { $0.address == PreviewFixtures.iPad }?.connected == true)
        #expect(peers.first { $0.address == PreviewFixtures.iPhone }?.connected == false)
        #expect(model.message == nil)
    }

    @Test func failedConnectStillRefreshesDeviceList() async throws {
        // The device rejects the command but its state changed anyway; the
        // list must show what the device reports, not what we last read.
        let model = PreviewFixtures.QCModel()
        let env = FakeEnvironment(audio: false, model: model, overrides: [
            .init(4, 1): { packet in
                if packet.op == .get { return [.status(.init(4, 1), [0, 0, 3])] }
                model.update { $0.peers[PreviewFixtures.iPad]?.connected = true }
                return [BMAPPacket(address: .init(4, 1), op: .error, payload: [8])]
            },
        ])
        let (app, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let iPad = try #require(app.snapshot?[PairedDevices.self]?.peers.first { $0.address == PreviewFixtures.iPad })
        await app.connect(iPad)
        #expect(app.message == .peerNoAnswer("aPad"))
        #expect(await eventually {
            app.snapshot?[PairedDevices.self]?.peers.first { $0.address == PreviewFixtures.iPad }?.connected == true
        })
    }

    @Test func connectMacAudioWaitsForCoreAudio() async throws {
        let env = FakeEnvironment(audio: false)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let local = try #require(model.snapshot?[PairedDevices.self]?.peers.first { $0.isLocal })
        Task { try? await Task.sleep(for: .milliseconds(100)); env.setAudio(true) }
        await model.connect(local)
        #expect(model.message == nil)
        #expect(model.macAudioAvailable)
    }

    @Test func connectMacAudioReportsWhenNoOutputAppears() async throws {
        let env = FakeEnvironment(audio: false)
        let (model, coordinator) = makeApp(env)
        model.macAudioDeadline = .milliseconds(200)
        coordinator.start()
        #expect(await ready(coordinator))
        let local = try #require(model.snapshot?[PairedDevices.self]?.peers.first { $0.isLocal })
        await model.connect(local)
        #expect(model.message == .macAudioDidNotAppear)
    }

    @Test func selectModeUpdatesSnapshotAndClearsPending() async {
        let env = FakeEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.selectMode(1)
        // Snapshots reach the model through the session's stream.
        #expect(await eventually { model.snapshot?[NoiseModes.self]?.current == 1 })
        #expect(model.pending.isEmpty)
    }

    @Test func reconnectOpensANewSession() async {
        let env = FakeEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.reconnect()
        #expect(await eventually { env.openCount == 2 })
        #expect(await ready(coordinator))
        #expect(coordinator.lastLinkLoss == nil)
    }

    @Test func failedPowerOffKeepsTheLink() async {
        // Unknown product whose sweep finds no 7.4: the command fails with featureUnavailable.
        let env = FakeEnvironment(identity: nil, overrides: [
            .init(7, 4): { _ in [BMAPPacket(address: .init(7, 4), op: .error, payload: [4])] },
        ])
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.powerOff()
        #expect(model.message == .featureUnavailable)
        #expect(coordinator.state == .attached(FakeEnvironment.headphonesAddress))
    }

    @Test func deliberateDetachIsNotALinkLoss() async {
        let env = FakeEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.powerOff()
        #expect(coordinator.state == .idle)
        #expect(coordinator.lastLinkLoss == nil)
    }

    @Test func dismissClearsLinkLossBanner() async {
        let env = FakeEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await env.lastDevice?.closeRemotely("out of range")
        #expect(await eventually { coordinator.lastLinkLoss == "out of range" })
        model.dismissMessage()
        #expect(coordinator.lastLinkLoss == nil)
    }

    @Test func renameUpdatesTheHeaderName() async {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.rename(to: "Krish QC")
        #expect(model.message == nil)
        #expect(model.headphonesName == "Krish QC")
    }

    @Test func blankRenameIsIgnored() async {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let before = model.headphonesName
        await model.rename(to: "   ")
        #expect(model.headphonesName == before)
        #expect(model.message == nil)
    }

    /// An unrecognised QC35-style product: 1.6 noise cancelling, no 31.x block.
    private func classicEnvironment() -> FakeEnvironment {
        let level = Mutex<UInt8>(1)
        var overrides: [FunctionAddress: ScriptedDevice.Handler] = [
            .init(1, 6): { packet in
                if packet.op == .setGet, let first = packet.payload.first { level.withLock { $0 = first } }
                return [.status(.init(1, 6), [level.withLock { $0 }, 0x0B])]
            },
            // No function-block listing, as on older products.
            .init(0, 2): { _ in [BMAPPacket(address: .init(0, 2), op: .error, payload: [4])] },
        ]
        for function: UInt8 in [1, 3, 6, 10] {
            overrides[.init(31, function)] = { _ in [BMAPPacket(address: .init(31, function), op: .error, payload: [3])] }
        }
        return FakeEnvironment(identity: ProductIdentity(vendorID: ProductIdentity.boseVendorID, productID: 0x4020),
                               overrides: overrides)
    }

    @Test func classicProductGetsOffLowHigh() async {
        let env = classicEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        #expect(model.snapshot?[ClassicNoiseCancelling.self]?.level == .high)
        #expect(model.snapshot?.has(NoiseModes.self) == false)
        await model.setClassicNoiseCancelling(.low)
        #expect(model.message == nil)
        #expect(await eventually { model.snapshot?[ClassicNoiseCancelling.self]?.level == .low })
    }

    @Test func ancCommandUsesClassicControl() async throws {
        let env = classicEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        _ = try await model.setNoiseCancellation(false)
        #expect(await eventually { model.snapshot?[ClassicNoiseCancelling.self]?.level == .off })
        _ = try await model.setNoiseCancellation(true)
        #expect(await eventually { model.snapshot?[ClassicNoiseCancelling.self]?.level == .high })
    }

    /// Writes (anything but a read) the app has sent to `addresses`.
    private func changes(_ env: FakeEnvironment, to addresses: Set<FunctionAddress>) async -> Int {
        guard let device = env.lastDevice else { return 0 }
        return await device.writes.filter { addresses.contains($0.address) && $0.op != .get }.count
    }

    @Test func reselectingTheCurrentModeSendsNothing() async throws {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let current = try #require(model.snapshot?[NoiseModes.self]?.current)
        let before = await changes(env, to: [FunctionAddress(31, 3)])
        await model.selectMode(current)
        #expect(model.message == nil)
        let afterSame = await changes(env, to: [FunctionAddress(31, 3)])
        #expect(afterSame == before)

        await model.selectMode(current == 0 ? 1 : 0)
        let afterOther = await changes(env, to: [FunctionAddress(31, 3)])
        #expect(afterOther == before + 1)
    }

    @Test func adjustedModeCanBeReapplied() async {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.selectMode(0)
        await model.setImmersiveAudio(.motion)
        // The headphones report no saved mode once its settings change.
        #expect(await eventually { model.snapshot?[NoiseModes.self]?.current == nil })
        let before = await changes(env, to: [FunctionAddress(31, 3)])
        await model.selectMode(0)
        let after = await changes(env, to: [FunctionAddress(31, 3)])
        #expect(after == before + 1)
    }

    @Test func unchangedSettingsSendNothing() async throws {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let snapshot = try #require(model.snapshot)
        let controls: Set<FunctionAddress> = [.init(1, 4), .init(1, 7), .init(1, 9), .init(1, 10), .init(1, 11),
                                              .init(31, 10)]
        let before = await changes(env, to: controls)

        let cancelling = try #require(snapshot[NoiseCancelling.self])
        await model.setNoiseCancellingEnabled(cancelling.enabled)
        await model.setNoiseCancellingStrength(cancelling.strength)
        await model.setImmersiveAudio(try #require(snapshot[ImmersiveAudio.self]).setting)
        await model.setMultipoint(try #require(snapshot[Multipoint.self]).enabled)
        await model.setShortcutAction(try #require(snapshot[ShortcutButton.self]).action)
        if let sidetone = snapshot[Sidetone.self] { await model.setSidetone(sidetone.level) }
        await model.setAutoOff(minutes: try #require(snapshot[AutoOff.self]).minutes)
        if let band = snapshot[Equalizer.self]?.bands.first { await model.setEQ(band: band.id, value: band.value) }

        #expect(model.message == nil)
        let after = await changes(env, to: controls)
        #expect(after == before)
    }

    @Test func autoOffChangeIsSentAndShown() async throws {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.setAutoOff(minutes: 20)
        #expect(model.message == nil)
        let shown = await eventually { model.snapshot?[AutoOff.self]?.minutes == 20 }
        #expect(shown)
        let sent = await changes(env, to: [.init(1, 4)])
        #expect(sent == 1)
    }

    @Test func unchangedClassicLevelSendsNothing() async throws {
        let env = classicEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let level = try #require(model.snapshot?[ClassicNoiseCancelling.self]?.level)
        let before = await changes(env, to: [.init(1, 6)])
        await model.setClassicNoiseCancelling(level)
        let after = await changes(env, to: [.init(1, 6)])
        #expect(after == before)
    }

    @Test func immersiveChangeRereadsCurrentMode() async {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.setImmersiveAudio(.motion)
        #expect(await eventually { model.snapshot?[ImmersiveAudio.self]?.setting == .motion })
        // Live settings no longer match a saved mode.
        #expect(await eventually { model.snapshot?[NoiseModes.self]?.current == nil })
    }

    @Test func modeChangeRereadsNoiseCancelling() async {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.setNoiseCancellingStrength(4)
        #expect(await eventually { model.snapshot?[NoiseCancelling.self]?.strength == 4 })
        // The headphones report no saved mode once its settings change.
        #expect(await eventually { model.snapshot?[NoiseModes.self]?.current == nil })
        await model.selectMode(0)   // Quiet preset: strongest
        #expect(await eventually { model.snapshot?[NoiseCancelling.self]?.strength == 10 })
    }

    @Test func modeChangeRereadsImmersiveAudio() async {
        let env = FakeEnvironment(identity: PreviewFixtures.qc2Identity)
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        await model.setImmersiveAudio(.still)
        await model.selectMode(1)
        #expect(await eventually { model.snapshot?[ImmersiveAudio.self]?.setting == .off })
    }

    @Test func diagnosticsIncludeIdentityAndCapabilities() async {
        let env = FakeEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let text = model.copyDiagnostics()
        #expect(text.contains("product 0x4075"))
        #expect(text.contains("capabilities (seed)"))
        #expect(text.contains("31.3"))
    }
}

@Suite struct UserMessageTests {
    @Test func userMessageMapping() {
        let message = UserMessage.from(TransportError.device(.temporaryFailure, .init(4, 1)), peerName: "iPad")
        #expect(message == .peerNoAnswer("iPad"))
        #expect(message.text == "iPad didn't answer. Make sure it's awake, nearby, and Bluetooth is on.")
    }

    @Test func deviceCodesMapToSpecificMessages() {
        #expect(UserMessage.from(TransportError.device(.dataUnavailable, .init(4, 1)), peerName: "iPad") == .peerUnavailable("iPad"))
        #expect(UserMessage.from(TransportError.device(.deviceNotFound, .init(4, 1)), peerName: "iPad") == .peerNotPaired("iPad"))
        #expect(UserMessage.from(TransportError.device(.deviceBusy, .init(4, 1)), peerName: nil) == .headphonesBusy)
    }

    @Test func error13MeansMultipointIsOff() {
        // Observed on a 0x4083: CONNECT returns 13 only while multipoint is off.
        let message = UserMessage.from(TransportError.device(.other(13), .init(4, 1)), peerName: "iPhone")
        #expect(message == .multipointOff("iPhone"))
        #expect(message.text.contains("Multipoint"))
    }

    @Test func transportFailuresMap() {
        #expect(UserMessage.from(TransportError.linkClosed("x"), peerName: nil) == .linkLost)
        #expect(UserMessage.from(TransportError.openFailed(.notConnected), peerName: nil) == .headphonesNotConnected)
        #expect(UserMessage.from(TransportError.openFailed(.noControlChannel), peerName: nil) == .channelOpenFailed)
        #expect(UserMessage.from(SessionError.featureUnavailable(Power.id), peerName: nil) == .featureUnavailable)
    }
}

@Suite struct SliderDraftTests {
    @Test func dragBackToStartStillCommitsFinalValue() {
        var draft = SliderDraft(value: 0)
        draft.beginEditing()
        #expect(draft.userMoved(to: 1) == 1)
        #expect(draft.userMoved(to: 0) == 0)
    }

    @Test func repeatedValueIsNotResent() {
        var draft = SliderDraft(value: 0)
        draft.beginEditing()
        #expect(draft.userMoved(to: 2) == 2)
        #expect(draft.userMoved(to: 2) == nil)
    }

    @Test func snapshotDoesNotMoveThumbWhileDragging() {
        var draft = SliderDraft(value: 0)
        draft.beginEditing()
        _ = draft.userMoved(to: 3)
        draft.snapshotChanged(to: 1)
        #expect(draft.value == 3)
        draft.endEditing()
        draft.snapshotChanged(to: 3)
        #expect(draft.value == 3)
    }

    @Test func snapshotUpdatesThumbWhenIdle() {
        var draft = SliderDraft(value: 0)
        draft.snapshotChanged(to: -4)
        #expect(draft.value == -4)
        #expect(draft.userMoved(to: -4) == nil)
    }
}

@Suite @MainActor struct CommandTests {
    private func readyApp(_ env: FakeEnvironment = FakeEnvironment()) async -> AppModel {
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        _ = await eventually { coordinator.snapshot?.phase == .ready }
        return model
    }

    @Test func ancOffFallsBackToAwareModeWithoutASwitch() async throws {
        let model = await readyApp()   // 0x4075: no on/off switch known
        let summary = try await model.setNoiseCancellation(false)
        #expect(summary == "Noise cancelling is off — Aware.")
        #expect(await eventually { model.snapshot?[NoiseModes.self]?.current == 1 })
    }

    @Test func ancOffUsesTheSwitchWhenAvailable() async throws {
        let model = await readyApp(FakeEnvironment(identity: PreviewFixtures.qc2Identity))
        let summary = try await model.setNoiseCancellation(false)
        #expect(summary == "Noise cancelling is off.")
        #expect(await eventually { model.snapshot?[NoiseCancelling.self]?.enabled == false })
        #expect(await eventually { model.snapshot?[NoiseModes.self]?.current == nil })   // now custom
    }

    @Test func strengthCommand() async throws {
        let model = await readyApp(FakeEnvironment(identity: PreviewFixtures.qc2Identity))
        try await model.setNoiseCancellingStrengthCommand(7)
        #expect(await eventually { model.snapshot?[NoiseCancelling.self]?.strength == 7 })
        await #expect(throws: CommandError.self) { try await model.setNoiseCancellingStrengthCommand(11) }
    }

    @Test func modeByPhrase() async throws {
        let model = await readyApp()
        #expect(try await model.setNoiseMode("quiet").index == 0)
    }

    @Test func unknownModeListsChoices() async {
        let model = await readyApp()
        await #expect(throws: CommandError.unknownMode("party", available: ["Quiet", "Aware"])) {
            try await model.setNoiseMode("party")
        }
    }

    @Test func commandsFailClearlyWhenDisconnected() async {
        let (model, coordinator) = makeApp(FakeEnvironment(connected: false, audio: false))
        coordinator.start()
        await #expect(throws: CommandError.notConnected) { try await model.setNoiseCancellation(true) }
        #expect(throws: CommandError.notConnected) { try model.batteryStatus() }
    }

    @Test func connectDeviceByName() async throws {
        let model = await readyApp()
        let peer = try await model.connectDevice(named: "apad")
        #expect(peer.address == PreviewFixtures.iPad)
        #expect(await eventually {
            model.snapshot?[PairedDevices.self]?.peers.first { $0.address == PreviewFixtures.iPad }?.connected == true
        })
    }

    @Test func unknownDeviceIsReported() async {
        let model = await readyApp()
        await #expect(throws: CommandError.unknownDevice("watch")) { try await model.connectDevice(named: "watch") }
    }

    @Test func immersiveCommandOnQC2() async throws {
        let model = await readyApp(FakeEnvironment(identity: PreviewFixtures.qc2Identity))
        try await model.setImmersiveAudioCommand(.motion)
        #expect(await eventually { model.snapshot?[ImmersiveAudio.self]?.setting == .motion })
    }

    @Test func immersiveCommandUnavailableWithoutFeature() async {
        let model = await readyApp()   // 0x4075: not seeded
        await #expect(throws: CommandError.unavailable("Immersive Audio")) {
            try await model.setImmersiveAudioCommand(.still)
        }
    }

    @Test func shortcutCommandOnQC2() async throws {
        let model = await readyApp(FakeEnvironment(identity: PreviewFixtures.qc2Identity))
        try await model.setShortcutCommand(.spotifyTap)
        #expect(await eventually { model.snapshot?[ShortcutButton.self]?.action == .spotifyTap })
    }

    @Test func shortcutCommandUnavailableWithoutFeature() async {
        let model = await readyApp()   // 0x4075: not seeded
        await #expect(throws: CommandError.unavailable("the Shortcut button")) {
            try await model.setShortcutCommand(.off)
        }
    }

    @Test func batteryStatusDescribesLevel() async throws {
        let model = await readyApp()
        let status = try model.batteryStatus()
        #expect(status.percent == 30)
        #expect(status.summary == "Bose QC Headphones is at 30%.")
    }
}

@Suite @MainActor struct HammerspoonSetupTests {
    func scratch() throws -> (config: URL, script: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("HammerspoonSetup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = root.appendingPathComponent("bosectl.lua")
        try "-- helper\n".write(to: script, atomically: true, encoding: .utf8)
        return (root.appendingPathComponent(".hammerspoon"), script)
    }

    @Test func installingSetsUpTheConfigAndReloadsHammerspoon() async throws {
        let (config, script) = try scratch()
        let (model, _) = makeApp(FakeEnvironment())
        var reloads = 0
        model.hammerspoonHelper = HammerspoonHelper(configDirectory: config, script: script)
        model.hammerspoonInstalled = { true }
        model.reloadHammerspoon = { reloads += 1 }
        model.refreshHammerspoonStatus()
        #expect(model.hammerspoonStatus == .notInstalled)

        await model.installHammerspoonHelper()
        #expect(model.hammerspoonStatus == .installed)
        #expect(model.message == nil)
        #expect(reloads == 1)
    }

    @Test func noHammerspoonMeansNothingToOffer() throws {
        let (config, script) = try scratch()
        let (model, _) = makeApp(FakeEnvironment())
        model.hammerspoonHelper = HammerspoonHelper(configDirectory: config, script: script)
        model.hammerspoonInstalled = { false }
        model.refreshHammerspoonStatus()
        #expect(model.hammerspoonStatus == .unavailable)
    }

    @Test func aFailedInstallIsReportedAndDoesNotReload() async throws {
        let (config, script) = try scratch()
        // The config folder's path is taken by a file, so it can't be created.
        try "".write(to: config, atomically: true, encoding: .utf8)
        let (model, _) = makeApp(FakeEnvironment())
        var reloads = 0
        model.hammerspoonHelper = HammerspoonHelper(configDirectory: config, script: script)
        model.hammerspoonInstalled = { true }
        model.reloadHammerspoon = { reloads += 1 }
        await model.installHammerspoonHelper()
        #expect(reloads == 0)
        guard case .hammerspoonSetupFailed = model.message else {
            Issue.record("expected a setup failure, got \(String(describing: model.message))")
            return
        }
    }
}

@Suite @MainActor struct DiagnosticReportTests {
    func destination() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ReportTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func contents(of zip: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-l", zip.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    @Test func savesAReportWithAScanThenReconnects() async throws {
        let env = FakeEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        var revealed: URL?
        model.reportDestination = try destination()
        model.revealReport = { revealed = $0 }

        await model.saveDiagnosticReport()

        let zip = try #require(revealed)
        let listing = try contents(of: zip)
        #expect(listing.contains("summary.txt"))
        #expect(listing.contains("headphones-scan.json"))
        #expect(model.message == .reportSaved(zip.lastPathComponent))
        #expect(model.reportProgress == nil)
        #expect(await ready(coordinator))
        #expect(env.openCount == 3)   // the session, the scan, the session again
    }

    @Test func savesAReportEvenWithoutHeadphones() async throws {
        let env = FakeEnvironment(connected: false, audio: false)
        let (model, _) = makeApp(env)
        var revealed: URL?
        model.reportDestination = try destination()
        model.revealReport = { revealed = $0 }

        await model.saveDiagnosticReport()

        let zip = try #require(revealed)
        let listing = try contents(of: zip)
        #expect(listing.contains("summary.txt"))
        #expect(!listing.contains("headphones-scan.json"))
        #expect(env.openCount == 0)
    }

    @Test func summaryDescribesTheMacAndPairedHeadphones() async {
        let env = FakeEnvironment()
        let (model, coordinator) = makeApp(env)
        coordinator.start()
        #expect(await ready(coordinator))
        let text = model.diagnosticsSummary()
        #expect(text.contains("macOS"))
        #expect(text.contains("paired: Bose QC Headphones"))
        #expect(text.contains("product 0x4075"))
    }
}
