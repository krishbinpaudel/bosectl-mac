import BMAP
import BoseKit
import BoseSystem
import BoseTransport
import Foundation
import Observation

/// A command in progress, for progress indicators.
public enum PendingAction: Hashable, Sendable {
    case mode
    case eq(band: Int)
    case sidetone
    case autoOff
    case rename
    case multipoint
    case immersive
    case cancelling
    case classicCancelling
    case shortcut
    case pairing
    case peer(BluetoothAddress)
    case macAudio
    case power
}

/// The user must choose which device to drop before `target` can connect.
public struct PeerSwitchPrompt: Identifiable, Equatable, Sendable {
    public let target: Peer
    public let candidates: [Peer]
    public var id: BluetoothAddress { target.address }
}

/// View state and user intents. Views read from here and call these methods;
/// nothing in the UI layer touches the session or BMAP directly.
@MainActor @Observable
public final class AppModel {
    public let preferences: Preferences
    public let coordinator: ConnectionCoordinator

    public private(set) var pending: Set<PendingAction> = []
    public internal(set) var message: UserMessage?
    public private(set) var macAudioAvailable = false
    public private(set) var launchAtLogin = LoginItem.isEnabled
    public var pendingSwitch: PeerSwitchPrompt?
    /// Whether the Hammerspoon helper can be, or already is, set up.
    public private(set) var hammerspoonStatus: HammerspoonHelper.Status = .unavailable
    /// What a diagnostic report being saved is doing; nil when none is.
    public private(set) var reportProgress: String?
    public internal(set) var update: UpdateState = .idle
    @ObservationIgnored var updates = UpdateActions.live

    /// The mode shortcut couldn't be registered (another app has it).
    public private(set) var modeShortcutTaken = false
    /// Called when the mode shortcut is pressed (the app cycles and shows a HUD).
    @ObservationIgnored public var onModeShortcut: (@MainActor () -> Void)?
    @ObservationIgnored private var modeHotKey: GlobalHotKey?

    /// Set by the app; nil (tests, previews) posts nothing.
    @ObservationIgnored public var batteryNotifier: (any BatteryNotifier)?
    @ObservationIgnored var reportDestination = DiagnosticReport.desktop
    @ObservationIgnored var revealReport: @MainActor (URL) -> Void = { DiagnosticReport.reveal($0) }

    @ObservationIgnored var hammerspoonHelper = HammerspoonHelper()
    @ObservationIgnored var hammerspoonInstalled: @MainActor () -> Bool = { HammerspoonApp.isInstalled }
    @ObservationIgnored var reloadHammerspoon: @MainActor () async -> Void = { await HammerspoonApp.reload() }

    /// How long to wait for macOS to add or remove the audio output.
    @ObservationIgnored var macAudioDeadline: Duration = .seconds(5)
    @ObservationIgnored private let environment: any HeadphoneEnvironment
    @ObservationIgnored private var audioListener: Task<Void, Never>?

    public init(preferences: Preferences, coordinator: ConnectionCoordinator, environment: any HeadphoneEnvironment) {
        self.preferences = preferences
        self.coordinator = coordinator
        self.environment = environment
        coordinator.onSessionStarted = { [weak self] session in
            guard let self else { return }
            await session.setMenuBarBatteryVisible(self.preferences.showBatteryInMenuBar)
            self.refreshMacAudio()
        }
        coordinator.onBatteryChanged = { [weak self] headphones, snapshot in
            self?.checkLowBattery(headphones, snapshot)
        }
        let changes = environment.audioChanges()
        audioListener = Task { [weak self] in
            for await _ in changes { self?.refreshMacAudio() }
        }
        refreshMacAudio()
        refreshHammerspoonStatus()
    }

    // MARK: - Derived state

    public var snapshot: DeviceSnapshot? { coordinator.snapshot }
    public var isReady: Bool { coordinator.session != nil && snapshot?.phase == .ready }

    /// Devices holding the headphones' audio connections right now.
    public var audioSlotsInUse: [Peer] {
        PeerSwitchPolicy.slotHolders(peers: snapshot?[PairedDevices.self]?.peers ?? [],
                                     macAudioActive: macAudioAvailable)
    }

    // MARK: - Lifecycle

    public func popoverOpened() {
        refreshMacAudio()
        refreshHammerspoonStatus()
        Task { await coordinator.refreshPaired() }
        guard let session = coordinator.session else { return }
        Task {
            await session.setWatching(true)
            await session.refresh()
        }
    }

    public func popoverClosed() {
        pendingSwitch = nil
        guard let session = coordinator.session else { return }
        Task { await session.setWatching(false) }
    }

    public func connect() async {
        message = nil
        await coordinator.userRequestedConnect()
        if case .failed(let failure) = coordinator.state { message = failure }
    }

    /// Switches control to other paired Bose headphones.
    public func switchHeadphones(to address: BluetoothAddress) async {
        message = nil
        await coordinator.switchHeadphones(to: address)
        if case .failed(let failure) = coordinator.state { message = failure }
    }

    public func reconnect() async {
        await coordinator.detach()
        await connect()
    }

    public func refresh() async {
        refreshMacAudio()
        await coordinator.session?.refresh()
    }

    public func dismissMessage() {
        message = nil
        coordinator.clearLinkLoss()
    }

    // MARK: - Settings

    public func selectMode(_ index: Int) async {
        // The headphones report no current mode once its settings are changed,
        // so a match here means the mode is applied exactly as saved.
        if isAlready(NoiseModes.self, { $0.current == index }) { return }
        await run(.mode) { session in
            try await session.perform(NoiseModes.self) { feature, context, state throws(TransportError) in
                try await feature.select(index, in: state, context: context)
            }
            // Each mode carries its own cancelling level and Immersive Audio preset.
            await session.refresh([NoiseCancelling.id, ImmersiveAudio.id])
        }
    }

    public func setNoiseCancellingStrength(_ strength: Int) async {
        if isAlready(NoiseCancelling.self, { $0.strength == strength }) { return }
        await run(.cancelling) { session in
            try await session.perform(NoiseCancelling.self) { feature, context, _ throws(TransportError) in
                try await feature.set(strength: strength, context: context)
            }
            await session.refresh([NoiseModes.id])
        }
    }

    public func setNoiseCancellingEnabled(_ enabled: Bool) async {
        if isAlready(NoiseCancelling.self, { $0.enabled == enabled }) { return }
        await run(.cancelling) { session in
            try await session.perform(NoiseCancelling.self) { feature, context, _ throws(TransportError) in
                try await feature.set(enabled: enabled, context: context)
            }
            await session.refresh([NoiseModes.id])
        }
    }

    public func setClassicNoiseCancelling(_ level: ClassicNoiseCancelling.Level) async {
        if isAlready(ClassicNoiseCancelling.self, { $0.level == level }) { return }
        await run(.classicCancelling) { session in
            try await session.perform(ClassicNoiseCancelling.self) { feature, context, _ throws(TransportError) in
                try await feature.set(level, context: context)
            }
        }
    }

    public func setShortcutAction(_ action: ShortcutButton.Action) async {
        if isAlready(ShortcutButton.self, { $0.action == action }) { return }
        await run(.shortcut) { session in
            try await session.perform(ShortcutButton.self) { feature, context, _ throws(TransportError) in
                try await feature.set(action, context: context)
            }
        }
    }

    public func setImmersiveAudio(_ setting: ImmersiveAudio.Setting) async {
        if isAlready(ImmersiveAudio.self, { $0.setting == setting }) { return }
        await run(.immersive) { session in
            try await session.perform(ImmersiveAudio.self) { feature, context, _ throws(TransportError) in
                try await feature.set(setting, context: context)
            }
            // The live settings may no longer match the saved mode.
            await session.refresh([NoiseModes.id])
        }
    }

    public func setEQ(band: Int, value: Int) async {
        if isAlready(Equalizer.self, { $0.bands.first { $0.id == band }?.value == value }) { return }
        await run(.eq(band: band)) { session in
            try await session.perform(Equalizer.self) { feature, context, state throws(TransportError) in
                try await feature.set(band: band, to: value, in: state, context: context)
            }
        }
    }

    public func setAutoOff(minutes: Int) async {
        if isAlready(AutoOff.self, { $0.minutes == minutes }) { return }
        await run(.autoOff) { session in
            try await session.perform(AutoOff.self) { feature, context, state throws(TransportError) in
                try await feature.set(minutes, from: state, context: context)
            }
        }
    }

    public func setSidetone(_ level: Int) async {
        if isAlready(Sidetone.self, { $0.level == level }) { return }
        await run(.sidetone) { session in
            try await session.perform(Sidetone.self) { feature, context, _ throws(TransportError) in
                try await feature.set(level, context: context)
            }
        }
    }

    /// Renames the headphones. Blank names are ignored; long ones are cut to
    /// what the headphones accept.
    public func rename(to name: String) async {
        guard ProductInfo.encodedName(name) != nil else { return }
        await run(.rename) { session in
            try await session.perform(ProductInfo.self) { feature, context, state throws(TransportError) in
                try await feature.rename(to: name, from: state, context: context)
            }
        }
        // macOS learns the new Bluetooth name on its own; pick it up for the picker.
        await coordinator.refreshPaired()
    }

    public func setMultipoint(_ enabled: Bool) async {
        if isAlready(Multipoint.self, { $0.enabled == enabled }) { return }
        await run(.multipoint) { session in
            try await session.perform(Multipoint.self) { feature, context, _ throws(TransportError) in
                try await feature.set(enabled, context: context)
            }
            await session.refresh([PairedDevices.id])
        }
    }

    public func enterPairingMode() async {
        await run(.pairing) { session in
            try await session.perform(PairingMode.self) { feature, context, _ throws(TransportError) in
                try await feature.enter(context: context)
            }
        }
    }

    public func powerOff() async {
        var poweredOff = false
        await run(.power) { session in
            try await session.perform(Power.self) { feature, context, state throws(TransportError) in
                try await feature.powerOff(context: context)
                return state
            }
            poweredOff = true
        }
        // The headphones are going away; close our side now rather than waiting
        // for the link to time out. On failure they're still on, so keep the link.
        if poweredOff { await coordinator.detach() }
    }

    public func setShowBatteryInMenuBar(_ visible: Bool) {
        preferences.showBatteryInMenuBar = visible
        guard let session = coordinator.session else { return }
        Task { await session.setMenuBarBatteryVisible(visible) }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
        } catch {
            message = .loginItemFailed(error.localizedDescription)
        }
        launchAtLogin = LoginItem.isEnabled
    }

    /// Notifies at 20% and 10% (see `LowBatteryAlerts`), once per discharge.
    private func checkLowBattery(_ headphones: PairedHeadphones, _ snapshot: DeviceSnapshot) {
        guard let battery = snapshot[Battery.self] else { return }
        let key = headphones.address.description
        let next = LowBatteryAlerts.next(percent: battery.percent, charging: battery.charging,
                                         alerted: preferences.lowBatteryAlerted[key])
        if preferences.lowBatteryAlerted[key] != next.alerted { preferences.lowBatteryAlerted[key] = next.alerted }
        guard next.alert != nil, preferences.lowBatteryNotifications, let batteryNotifier else { return }
        let name = snapshot[ProductInfo.self]?.name.nilIfEmpty ?? headphones.name
        Log.record("Low battery: \(battery.percent)%")
        Task { await batteryNotifier.post(title: "Low Battery", body: Self.lowBatteryText(name, battery.percent)) }
    }

    static func lowBatteryText(_ name: String, _ percent: Int) -> String {
        "\(name): \(percent)% battery remaining."
    }

    /// Posts a sample at 10% (`--test-low-battery-notification`), to see it
    /// and grant permission without draining the headphones.
    public func postTestLowBatteryNotification() async {
        await coordinator.refreshPaired()
        let name = coordinator.headphones?.name ?? coordinator.paired.first?.name ?? "Headphones"
        await batteryNotifier?.post(title: "Low Battery", body: Self.lowBatteryText(name, 10))
    }

    // MARK: - Mode shortcut

    /// Starts listening for the mode shortcut. The app calls this; tests don't.
    public func enableModeShortcut() {
        if modeHotKey == nil { modeHotKey = GlobalHotKey() }
        applyModeShortcut()
    }

    /// nil turns the shortcut off.
    public func setModeShortcut(_ shortcut: GlobalShortcut?) {
        preferences.modeShortcut = shortcut
        applyModeShortcut()
        Log.record("Mode shortcut: \(shortcut?.symbols ?? "off")\(modeShortcutTaken ? " (taken by another app)" : "")")
    }

    /// While a new shortcut is being typed, so the current one doesn't fire.
    public func suspendModeShortcut() { modeHotKey?.unregister() }
    public func resumeModeShortcut() { applyModeShortcut() }

    private func applyModeShortcut() {
        guard let modeHotKey else { return }
        guard let shortcut = preferences.modeShortcut else {
            modeHotKey.unregister()
            modeShortcutTaken = false
            return
        }
        modeShortcutTaken = !modeHotKey.register(shortcut) { [weak self] in self?.onModeShortcut?() }
    }

    func refreshHammerspoonStatus() {
        hammerspoonStatus = hammerspoonHelper.status(hammerspoonInstalled: hammerspoonInstalled())
    }

    /// Adds the helper to Hammerspoon's config (if it isn't there already) and
    /// restarts Hammerspoon so it takes effect.
    public func installHammerspoonHelper() async {
        do {
            try hammerspoonHelper.install()
        } catch {
            message = .hammerspoonSetupFailed(error.localizedDescription)
            refreshHammerspoonStatus()
            return
        }
        Log.record("Hammerspoon helper installed in \(hammerspoonHelper.configDirectory.path)")
        refreshHammerspoonStatus()
        await reloadHammerspoon()
    }

    // MARK: - Devices

    /// Connects `peer`, making room first if both audio connections are in use.
    public func connect(_ peer: Peer) async {
        if peer.isLocal {
            await connectMacAudio(peer)
            return
        }
        let input = PeerSwitchPolicy.Input(peers: snapshot?[PairedDevices.self]?.peers ?? [], target: peer,
                                           macAudioActive: macAudioAvailable,
                                           askUser: preferences.confirmBeforeSwitch)
        switch PeerSwitchPolicy.decide(input) {
        case .connectDirectly:
            await connectRemote(peer)
        case .askUser(let candidates):
            pendingSwitch = PeerSwitchPrompt(target: peer, candidates: candidates)
        case .dropThenConnect(let victim):
            guard await disconnectQuietly(victim) else { return }
            await connectRemote(peer)
        }
    }

    public func confirmSwitch(dropping victim: Peer) async {
        guard let prompt = pendingSwitch else { return }
        pendingSwitch = nil
        guard await disconnectQuietly(victim) else { return }
        if prompt.target.isLocal {
            await connectMacAudio(prompt.target)
        } else {
            await connectRemote(prompt.target)
        }
    }

    public func cancelSwitch() { pendingSwitch = nil }

    public func disconnect(_ peer: Peer) async {
        if peer.isLocal {
            await disconnectMacAudio(peer)
        } else {
            _ = await disconnectQuietly(peer)
        }
    }

    // MARK: - Diagnostics

    public func copyDiagnostics() -> String {
        (diagnosticsLines() + ["--- log ---"] + Log.file.tail(200)).joined(separator: "\n")
    }

    /// What bosectl knows right now, for a diagnostic report.
    func diagnosticsSummary() -> String {
        diagnosticsLines().joined(separator: "\n")
    }

    private func diagnosticsLines() -> [String] {
        var lines = ["bosectl diagnostics"] + DiagnosticReport.systemLines()
        for headphones in coordinator.paired {
            lines.append("paired: \(headphones.name) [\(headphones.address)] "
                         + "\(headphones.identity.map(String.init(describing:)) ?? "no Device ID record"), "
                         + "connected=\(headphones.connected) audio=\(environment.audioAvailable(for: headphones.address))")
        }
        if coordinator.paired.isEmpty { lines.append("paired: no Bose headphones found") }
        lines.append("state: \(coordinator.state)")
        if let reason = coordinator.lastLinkLoss { lines.append("last link loss: \(reason)") }
        if let message { lines.append("showing: \(message.text)") }
        if let headphones = coordinator.headphones {
            lines.append("headphones: \(headphones.name) [\(headphones.address)]")
        }
        if let snapshot {
            lines.append("identity: \(snapshot.identity.map(String.init(describing:)) ?? "unknown")")
            lines.append("profile: \(snapshot.profileName)")
            lines.append("phase: \(snapshot.phase)")
            if let info = snapshot[ProductInfo.self] { lines.append("firmware: \(info.firmware)") }
            if let caps = snapshot.capabilities {
                let list = caps.addresses.sorted { ($0.fblock, $0.function) < ($1.fblock, $1.function) }
                lines.append("capabilities (\(caps.source.rawValue)): \(list.map(\.description).joined(separator: " "))")
            }
            lines.append("features: \(snapshot.activeFeatures.map(\.rawValue).sorted().joined(separator: ", "))")
        }
        lines.append("mac audio: \(macAudioAvailable)")
        return lines
    }

    /// Collects logs and a read-only scan of the headphones into a zip on the
    /// Desktop and shows it in Finder. The control connection is closed for
    /// the scan (up to a minute) and reopened after.
    public func saveDiagnosticReport() async {
        guard reportProgress == nil else { return }
        message = nil
        reportProgress = "Gathering logs…"
        defer { reportProgress = nil }
        Log.record("Saving a diagnostic report")
        var summary = diagnosticsLines()

        let scan: DeviceScanReport? = await coordinator.withChannelReleased { target in
            guard let target else {
                summary.append("scan: skipped, no headphones connected to this Mac")
                return nil
            }
            reportProgress = "Reading the headphones…"
            let profile = ProductProfiles.profile(for: target.identity)
            let channel: any ByteChannel
            do {
                channel = try await environment.openChannel(for: target, profile: profile)
            } catch {
                summary.append("scan: couldn't open the channel to \(target.name): \(error)")
                return nil
            }
            let report = await DeviceScan.run(channel: channel, identity: target.identity,
                                              fallbackName: target.name) { [weak self] done, total in
                await self?.setReportProgress("Reading the headphones… \(done * 100 / total)%")
            }
            summary.append("scan: \(report.responses.count) functions answered"
                           + (report.stoppedEarly.map { ", stopped early at \($0)" } ?? ""))
            return report
        }

        do {
            let zip = try await DiagnosticReport.save(summary: summary.joined(separator: "\n"),
                                                scan: try scan?.json(), to: reportDestination)
            Log.record("Diagnostic report saved: \(zip.lastPathComponent)")
            message = .reportSaved(zip.lastPathComponent)
            revealReport(zip)
        } catch {
            message = .reportFailed(error.localizedDescription)
        }
    }

    private func setReportProgress(_ text: String) {
        if reportProgress != nil { reportProgress = text }
    }

    // MARK: - Internals

    private func refreshMacAudio() {
        macAudioAvailable = environment.audioAvailable(for: coordinator.headphones?.address)
    }

    /// Runs a session command with progress tracking and error reporting.
    /// Whether the headphones already report the value a setter would send.
    /// Setters return early then: nothing to change, nothing on the wire.
    private func isAlready<F: Feature>(_ feature: F.Type, _ matches: (F.State) -> Bool) -> Bool {
        snapshot?[feature].map(matches) ?? false
    }

    private func run(_ action: PendingAction, peerName: String? = nil,
                     _ body: (DeviceSession) async throws -> Void) async {
        guard let session = coordinator.session else {
            message = .headphonesNotConnected
            return
        }
        message = nil
        pending.insert(action)
        defer { pending.remove(action) }
        do {
            try await body(session)
        } catch {
            message = UserMessage.from(error, peerName: peerName)
            Log.record("\(action) failed: \(error)", to: Log.ui, level: .error)
        }
    }

    private func connectRemote(_ peer: Peer) async {
        await run(.peer(peer.address), peerName: peer.displayName) { session in
            try await session.perform(PairedDevices.self) { feature, context, _ throws(TransportError) in
                try await feature.connect(peer, context: context)
            }
            await session.refresh([AudioSource.id])
        }
        // On failure the device may still have changed; show what it reports.
        if message != nil { await coordinator.session?.refresh([PairedDevices.id, AudioSource.id]) }
    }

    /// Disconnects `peer`. Returns false, with a message, on failure.
    private func disconnectQuietly(_ peer: Peer) async -> Bool {
        if peer.isLocal {
            await disconnectMacAudio(peer)
            return !macAudioAvailable
        }
        guard let session = coordinator.session else {
            message = .headphonesNotConnected
            return false
        }
        let action = PendingAction.peer(peer.address)
        message = nil
        pending.insert(action)
        defer { pending.remove(action) }
        do {
            try await session.perform(PairedDevices.self) { feature, context, _ throws(TransportError) in
                try await feature.disconnect(peer, context: context)
            }
            return true
        } catch TransportError.timeout {
            // The command was sent but the device still reports it connected.
            message = .couldNotDisconnect(peer.displayName)
        } catch {
            message = UserMessage.from(error, peerName: peer.displayName)
        }
        await session.refresh([PairedDevices.id, AudioSource.id])
        Log.record("Disconnect \(peer.displayName) failed: \(message?.text ?? "")", to: Log.ui, level: .error)
        return false
    }

    /// User-initiated only: asks the headphones to connect this Mac for audio,
    /// then waits for macOS to add the output.
    private func connectMacAudio(_ local: Peer) async {
        await run(.macAudio) { session in
            try await session.perform(PairedDevices.self) { feature, context, _ throws(TransportError) in
                try await feature.connect(local, context: context)
            }
        }
        guard message == nil else { return }
        let appeared = await environment.waitForAudio(available: true, for: coordinator.headphones?.address,
                                                      deadline: macAudioDeadline)
        refreshMacAudio()
        if !appeared { message = .macAudioDidNotAppear }
        await coordinator.session?.refresh([AudioSource.id, PairedDevices.id])
    }

    private func disconnectMacAudio(_ local: Peer) async {
        await run(.macAudio) { session in
            try await session.perform(PairedDevices.self) { feature, context, _ throws(TransportError) in
                try await feature.disconnect(local, context: context)
            }
        }
        guard message == nil else { return }
        let stillAvailable = await environment.waitForAudio(available: false, for: coordinator.headphones?.address,
                                                            deadline: macAudioDeadline)
        refreshMacAudio()
        if stillAvailable { message = .macAudioDidNotDisconnect }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
